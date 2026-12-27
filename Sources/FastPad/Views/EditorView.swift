import SwiftUI
import AppKit

/// Линейка с номерами строк: рисует только видимые строки и берёт номера из кэша начал строк.
final class LineNumberRulerView: NSRulerView {
    weak var textView: FastPadTextView?

    init(scrollView: NSScrollView, textView: FastPadTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 28
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateThicknessIfNeeded(for textView: FastPadTextView) {
        let digits = max(1, String(textView.totalLineCount).count)
        let desired = max(28, CGFloat(digits) * 8 + 18)
        if abs(ruleThickness - desired) > 0.5 {
            ruleThickness = desired
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer,
              let storage = textView.textStorage
        else { return }

        NSColor.textBackgroundColor.setFill()
        NSBezierPath(rect: bounds).fill()

        let ns = storage.mutableString as NSString
        textView.rebuildLineIndexIfNeeded()
        updateThicknessIfNeeded(for: textView)
        let visibleRect = textView.visibleRect
        let inset = textView.textContainerOrigin
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: container)

        let font = NSFont.monospacedDigitSystemFont(
            ofSize: max(9, (textView.font?.pointSize ?? 12) * 0.85),
            weight: .regular
        )
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let currentAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]

        let editorFont = textView.font
        let baselineOffset = textView.appliedBaselineOffset

        guard glyphRange.length > 0 else {
            let extra = layoutManager.extraLineFragmentRect
            if extra.height > 0 {
                let point = self.convert(NSPoint(x: 0, y: extra.origin.y + inset.y), from: textView)
                let band = NSRect(x: 0, y: point.y, width: self.bounds.width, height: extra.height)
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10).setFill()
                NSBezierPath(rect: band.intersection(self.bounds)).fill()

                let label = "1" as NSString
                let size = label.size(withAttributes: currentAttrs)
                let drawY: CGFloat
                if let editorFont {
                    let editorBaselineFromTop = extra.height + editorFont.descender - baselineOffset
                    drawY = point.y + editorBaselineFromTop - font.ascender
                } else {
                    drawY = point.y + (extra.height - size.height) / 2
                }
                let drawRect = NSRect(
                    x: 2,
                    y: drawY,
                    width: self.ruleThickness - 6,
                    height: size.height
                )
                label.draw(in: drawRect, withAttributes: currentAttrs)
            }
            return
        }
        let currentLine = textView.lineIndex(for: textView.selectedRange().location)

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { fragmentRect, _, _, range, _ in
            let charIndex = layoutManager.characterIndexForGlyph(at: range.location)
            let isLineStart = charIndex == 0
                || (charIndex > 0 && charIndex <= ns.length && ns.character(at: charIndex - 1) == 0x0A)
            guard isLineStart else { return }
            let lineIndex = textView.lineIndex(for: charIndex)
            let point = self.convert(
                NSPoint(x: 0, y: fragmentRect.origin.y + inset.y),
                from: textView
            )
            if lineIndex == currentLine {
                let band = NSRect(x: 0, y: point.y, width: self.bounds.width, height: fragmentRect.height)
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10).setFill()
                NSBezierPath(rect: band.intersection(self.bounds)).fill()
            }
            let number = lineIndex + 1
            let label = "\(number)" as NSString
            let attrs = lineIndex == currentLine ? currentAttrs : normalAttrs
            let size = label.size(withAttributes: attrs)
            let drawY: CGFloat
            if let editorFont {
                let editorBaselineFromTop = fragmentRect.height + editorFont.descender - baselineOffset
                drawY = point.y + editorBaselineFromTop - font.ascender
            } else {
                drawY = point.y + (fragmentRect.height - size.height) / 2
            }
            let drawRect = NSRect(
                x: 2,
                y: drawY,
                width: self.ruleThickness - 6,
                height: size.height
            )
            label.draw(in: drawRect, withAttributes: attrs)
        }
    }
}

final class FastPadTextView: NSTextView, NSTextStorageDelegate {
    var tabWidth: Int = 4
    var useSpacesForTab: Bool = true
    var lastTypography: EditorView.TypographyKey?
    var highlightedFormat: DocumentFormat?
    var syncedRevision = 0
    var appliedWordWrap: Bool?
    var appliedBaselineOffset: CGFloat = 0
    var showInvisibles: Bool = false

    // MARK: Line index

    private var lineStarts: [Int] = [0]
    private var lineIndexDirty = true

    func invalidateLineIndex() {
        lineIndexDirty = true
    }

    /// Поддерживаем начала строк по шагам: правка меняет только свой участок и сдвигает хвост.
    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters), !lineIndexDirty else { return }
        let oldStart = editedRange.location
        let newLength = editedRange.length
        // Большую правку (вставка файла, форматирование) проще пересчитать целиком при следующей отрисовке.
        if newLength > 4096 || abs(delta) > 4096 {
            lineIndexDirty = true
            return
        }
        let oldLength = newLength - delta
        let oldEnd = oldStart + max(0, oldLength)

        // Начала строк внутри изменённого участка пересчитываются, хвост сдвигается.
        var removeStart = lineStarts.count
        var low = 0, high = lineStarts.count
        while low < high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= oldStart { low = mid + 1 } else { high = mid }
        }
        removeStart = low
        var removeEnd = removeStart
        while removeEnd < lineStarts.count && lineStarts[removeEnd] <= oldEnd {
            removeEnd += 1
        }
        if delta != 0 {
            for i in removeEnd..<lineStarts.count {
                lineStarts[i] += delta
            }
        }
        if removeEnd > removeStart {
            lineStarts.removeSubrange(removeStart..<removeEnd)
        }
        if newLength > 0 {
            let ns = textStorage.mutableString as NSString
            var inserted: [Int] = []
            let end = oldStart + newLength
            var i = oldStart
            while i < end {
                if ns.character(at: i) == 0x0A {
                    inserted.append(i + 1)
                }
                i += 1
            }
            if !inserted.isEmpty {
                lineStarts.insert(contentsOf: inserted, at: removeStart)
            }
        }
    }

    func rebuildLineIndexIfNeeded() {
        guard lineIndexDirty else { return }
        lineIndexDirty = false
        var starts: [Int] = [0]
        guard let ns = textStorage?.mutableString else {
            lineStarts = starts
            return
        }
        let length = ns.length
        var buffer = [unichar](repeating: 0, count: 32_768)
        var position = 0
        while position < length {
            let count = min(buffer.count, length - position)
            ns.getCharacters(&buffer, range: NSRange(location: position, length: count))
            for i in 0..<count where buffer[i] == 0x0A {
                starts.append(position + i + 1)
            }
            position += count
        }
        lineStarts = starts
    }

    /// Номер строки (с нуля) для позиции в UTF-16.
    func lineIndex(for location: Int) -> Int {
        rebuildLineIndexIfNeeded()
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= location {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }

    /// Номер строки и колонки (с единицы) для позиции в UTF-16 через индекс начал строк.
    func lineAndColumn(for location: Int) -> (line: Int, column: Int) {
        let clamped = max(0, min(location, textStorage?.length ?? 0))
        let row = lineIndex(for: clamped)
        let start = lineStarts[row]
        var column = 1
        if let ns = textStorage?.mutableString, clamped > start {
            var index = start
            while index < clamped {
                if !(0xDC00...0xDFFF).contains(ns.character(at: index)) {
                    column += 1
                }
                index += 1
            }
        }
        return (row + 1, column)
    }

    var totalLineCount: Int {
        rebuildLineIndexIfNeeded()
        return lineStarts.count
    }

    // MARK: Multi-cursor

    /// Дополнительные курсоры и выделения; основное живёт в selectedRange().
    var extraSelections: [NSRange] = []
    var isApplyingMultiEdit = false
    var isMultiCursorChange = false
    var expectedMultiPrimary: NSRange?
    weak var lineNumberRuler: LineNumberRulerView?

    func clearExtraSelections() {
        guard !extraSelections.isEmpty || expectedMultiPrimary != nil else { return }
        extraSelections = []
        expectedMultiPrimary = nil
        needsDisplay = true
        lineNumberRuler?.needsDisplay = true
    }

    private func setMultiSelections(primary: NSRange, extras: [NSRange]) {
        isMultiCursorChange = true
        expectedMultiPrimary = primary
        extraSelections = extras.filter { !NSEqualRanges($0, primary) }
        setSelectedRange(primary)
        isMultiCursorChange = false
        needsDisplay = true
        lineNumberRuler?.needsDisplay = true
    }

    override func copy(_ sender: Any?) {
        guard !extraSelections.isEmpty else {
            super.copy(sender)
            return
        }
        let ns = string as NSString
        let ranges = ([selectedRange()] + extraSelections).sorted { $0.location < $1.location }
        let pieces = ranges.map { ns.substring(with: $0) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pieces.joined(separator: "\n"), forType: .string)
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        let text = (insertString as? String)
            ?? (insertString as? NSAttributedString)?.string
            ?? ""
        let appliesToMulti = !extraSelections.isEmpty
            && (replacementRange.location == NSNotFound || NSEqualRanges(replacementRange, selectedRange()))
        if appliesToMulti {
            let all = ([selectedRange()] + extraSelections)
            let edits = all.map { (range: $0, replacement: text) }
            applyMultiReplacement(edits)
            return
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        guard !extraSelections.isEmpty else {
            super.deleteBackward(sender)
            return
        }
        applyMultiDelete(forward: false)
    }

    override func deleteForward(_ sender: Any?) {
        guard !extraSelections.isEmpty else {
            super.deleteForward(sender)
            return
        }
        applyMultiDelete(forward: true)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, !extraSelections.isEmpty {
            clearExtraSelections()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if !extraSelections.isEmpty {
            clearExtraSelections()
            return
        }
        super.cancelOperation(sender)
    }

    private func applyMultiDelete(forward: Bool) {
        guard let storage = textStorage else { return }
        let ns = storage.mutableString as NSString
        let length = ns.length
        let all = ([selectedRange()] + extraSelections)
        var edits: [(range: NSRange, replacement: String)] = []
        var seen = Set<String>()
        for selection in all {
            let range: NSRange
            if selection.length > 0 {
                range = selection
            } else if forward {
                guard selection.location < length else { continue }
                range = ns.rangeOfComposedCharacterSequence(at: selection.location)
            } else {
                guard selection.location > 0 else { continue }
                range = ns.rangeOfComposedCharacterSequence(at: selection.location - 1)
            }
            let key = "\(range.location):\(range.length)"
            guard seen.insert(key).inserted else { continue }
            edits.append((range, ""))
        }
        guard !edits.isEmpty else {
            needsDisplay = true
            return
        }
        applyMultiReplacement(edits)
    }

    private func applyMultiReplacement(_ input: [(range: NSRange, replacement: String)]) {
        guard let storage = textStorage else { return }
        let edits = input.sorted { $0.range.location > $1.range.location }
        guard let first = edits.first, let last = edits.last else { return }
        let union = NSRange(location: last.range.location, length: NSMaxRange(first.range) - last.range.location)
        let original = (storage.mutableString as NSString).substring(with: union)
        let unionMutable = NSMutableString(string: original)
        for edit in edits {
            let local = NSRange(location: edit.range.location - union.location, length: edit.range.length)
            unionMutable.replaceCharacters(in: local, with: edit.replacement)
        }

        isApplyingMultiEdit = true
        breakUndoCoalescing()
        if shouldChangeText(in: union, replacementString: unionMutable as String) {
            storage.beginEditing()
            for edit in edits {
                storage.replaceCharacters(in: edit.range, with: edit.replacement)
            }
            storage.endEditing()
            didChangeText()
        }
        breakUndoCoalescing()

        var newRanges: [NSRange] = []
        var seen = Set<Int>()
        var cumulative = 0
        let ascending = input.sorted { $0.range.location < $1.range.location }
        for edit in ascending {
            let replacementLength = (edit.replacement as NSString).length
            let location = edit.range.location + cumulative + replacementLength
            if seen.insert(location).inserted {
                newRanges.append(NSRange(location: location, length: 0))
            }
            cumulative += replacementLength - edit.range.length
        }
        newRanges.sort { $0.location < $1.location }
        if let primary = newRanges.last {
            setMultiSelections(primary: primary, extras: Array(newRanges.dropLast()))
            scrollRangeToVisible(primary)
        } else {
            clearExtraSelections()
        }
        isApplyingMultiEdit = false
    }

    @objc func selectNextOccurrence(_ sender: Any?) {
        guard let storage = textStorage else { return }
        let ns = storage.mutableString as NSString
        var current = selectedRange()
        if current.length == 0 {
            guard ns.length > 0 else { NSSound.beep(); return }
            let location = min(current.location, ns.length - 1)
            current = Self.wordRange(at: location, in: ns)
            guard current.length > 0 else { NSSound.beep(); return }
        }
        let needle = ns.substring(with: current)
        guard !needle.isEmpty else { return }

        let all = [current] + extraSelections
        let start = all.map { NSMaxRange($0) }.max() ?? 0
        var found = ns.range(of: needle, options: [], range: NSRange(location: start, length: ns.length - start))
        if found.location == NSNotFound && start > 0 {
            found = ns.range(of: needle, options: [], range: NSRange(location: 0, length: min(start, ns.length)))
        }
        guard found.location != NSNotFound, !all.contains(where: { NSEqualRanges($0, found) }) else {
            NSSound.beep()
            return
        }
        setMultiSelections(primary: found, extras: all)
        scrollRangeToVisible(found)
    }

    private static func wordRange(at location: Int, in ns: NSString) -> NSRange {
        let wordSet = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        func isWord(_ index: Int) -> Bool {
            let unit = ns.character(at: index)
            guard let scalar = UnicodeScalar(unit) else { return false }
            return wordSet.contains(scalar)
        }
        guard location < ns.length, isWord(location) else { return NSRange(location: location, length: 0) }
        var start = location
        while start > 0 && isWord(start - 1) { start -= 1 }
        var end = location + 1
        while end < ns.length && isWord(end) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    @objc func goToLine(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Go to Line", "Перейти к строке")
        alert.informativeText = L10n.tr("Enter a line number", "Введите номер строки")
        alert.addButton(withTitle: L10n.tr("Go", "Перейти"))
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.stringValue = "\(lineIndex(for: selectedRange().location) + 1)"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let number = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              number >= 1 else { return }
        rebuildLineIndexIfNeeded()
        let index = min(number - 1, lineStarts.count - 1)
        let location = min(lineStarts[index], (string as NSString).length)
        clearExtraSelections()
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: location, length: 0))
        scrollRangeToVisible(NSRange(location: location, length: 0))
        needsDisplay = true
        lineNumberRuler?.needsDisplay = true
    }

    // MARK: Drag & drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !droppedFileURLs(from: sender).isEmpty {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !droppedFileURLs(from: sender).isEmpty {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if !droppedFileURLs(from: sender).isEmpty {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedFileURLs(from: sender)
        if !urls.isEmpty {
            Task { @MainActor in
                SessionManager.shared.openFiles(urls: urls)
            }
            return true
        }
        return super.performDragOperation(sender)
    }

    private func droppedFileURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    // MARK: Indentation

    override func insertTab(_ sender: Any?) {
        if useSpacesForTab {
            let nsString = string as NSString
            let sel = selectedRange()
            if sel.length == 0 {
                let lineRange = nsString.lineRange(for: NSRange(location: sel.location, length: 0))
                let column = sel.location - lineRange.location
                let spacesNeeded = tabWidth - (column % tabWidth)
                let spaces = String(repeating: " ", count: spacesNeeded)
                insertText(spaces, replacementRange: sel)
            } else {
                let lineRange = nsString.lineRange(for: sel)
                let block = nsString.substring(with: lineRange)
                let indent = String(repeating: " ", count: tabWidth)
                let lines = block.components(separatedBy: "\n")
                let indented = lines.enumerated().map { idx, line in
                    if idx == lines.count - 1 && line.isEmpty { return line }
                    return indent + line
                }.joined(separator: "\n")
                insertText(indented, replacementRange: lineRange)
            }
        } else {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        let nsString = string as NSString
        let sel = selectedRange()
        let lineRange = nsString.lineRange(for: sel)
        let block = nsString.substring(with: lineRange)
        let lines = block.components(separatedBy: "\n")
        var totalRemoved = 0
        var firstLineRemoved = 0

        let outdented = lines.enumerated().map { idx, line in
            var removed = 0
            var mutable = line
            if mutable.hasPrefix("\t") {
                mutable.removeFirst()
                removed = 1
            } else {
                while removed < tabWidth && mutable.hasPrefix(" ") {
                    mutable.removeFirst()
                    removed += 1
                }
            }
            if idx == 0 { firstLineRemoved = removed }
            totalRemoved += removed
            return mutable
        }.joined(separator: "\n")

        guard totalRemoved > 0 else { return }
        insertText(outdented, replacementRange: lineRange)
        let newLoc = max(lineRange.location, sel.location - firstLineRemoved)
        let newLen = max(0, sel.length - max(0, totalRemoved - firstLineRemoved))
        let maxLen = (string as NSString).length
        setSelectedRange(NSRange(location: min(newLoc, maxLen), length: min(newLen, max(0, maxLen - min(newLoc, maxLen)))))
    }

    // MARK: Drawing

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let textContainer, let storage = textStorage else { return }
        let origin = textContainerOrigin
        let selection = selectedRange()

        // Подсветка текущей строки.
        var lineRect: NSRect
        if storage.length == 0 {
            lineRect = layoutManager.extraLineFragmentRect
        } else {
            let location = min(selection.location, storage.length)
            let charIndex = min(location, storage.length - 1)
            let glyph = layoutManager.glyphIndexForCharacter(at: charIndex)
            let endsWithNewline = location >= storage.length
                && (storage.mutableString as NSString).character(at: storage.length - 1) == 0x0A
            if endsWithNewline, layoutManager.extraLineFragmentTextContainer != nil {
                lineRect = layoutManager.extraLineFragmentRect
            } else {
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
        }
        if lineRect.height > 0 {
            let highlight = NSRect(
                x: 0,
                y: lineRect.origin.y + origin.y,
                width: bounds.width,
                height: lineRect.height
            )
            NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(rect: highlight.intersection(rect)).fill()
        }

        // Дополнительные выделения и курсоры мультикурсора.
        guard !extraSelections.isEmpty else { return }
        let ns = storage.mutableString as NSString
        for extra in extraSelections {
            if extra.length > 0 {
                let glyphRange = layoutManager.glyphRange(forCharacterRange: extra, actualCharacterRange: nil)
                var bounding = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                bounding.origin.x += origin.x
                bounding.origin.y += origin.y
                bounding = bounding.intersection(rect)
                if !bounding.isEmpty {
                    NSColor.selectedTextBackgroundColor.withAlphaComponent(0.32).setFill()
                    NSBezierPath(rect: bounding).fill()
                }
            } else {
                let location = min(extra.location, ns.length)
                guard ns.length > 0 else { continue }
                let endsWithNewline = location >= ns.length
                    && ns.character(at: ns.length - 1) == 0x0A
                let fragment: NSRect
                let x: CGFloat
                if endsWithNewline {
                    fragment = layoutManager.extraLineFragmentRect
                    x = origin.x
                } else {
                    let charIndex = min(location, ns.length - 1)
                    let glyph = layoutManager.glyphIndexForCharacter(at: charIndex)
                    fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                    if location >= ns.length {
                        let bounding = layoutManager.boundingRect(
                            forGlyphRange: NSRange(location: glyph, length: 1),
                            in: textContainer
                        )
                        x = origin.x + bounding.maxX
                    } else {
                        x = origin.x + layoutManager.location(forGlyphAt: glyph).x
                    }
                }
                let caret = NSRect(x: x, y: fragment.origin.y + origin.y, width: 2, height: fragment.height)
                if caret.intersects(rect) {
                    NSColor.labelColor.setFill()
                    NSBezierPath(rect: caret).fill()
                }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if showInvisibles {
            drawInvisibles(in: dirtyRect)
        }
    }

    private func drawInvisibles(in dirtyRect: NSRect) {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else { return }
        let origin = textContainerOrigin
        let localRect = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: localRect, in: textContainer)
        guard glyphRange.length > 0 else { return }

        let ns = storage.mutableString as NSString
        let editorFont = self.font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let markerColor = NSColor.tertiaryLabelColor
        let markerFontSize = max(8, editorFont.pointSize * 0.85)
        let markerFont = NSFont.systemFont(ofSize: markerFontSize, weight: .regular)
        let markerAttrs: [NSAttributedString.Key: Any] = [
            .font: markerFont,
            .foregroundColor: markerColor,
        ]
        let newlineGlyph = "¬" as NSString
        let crGlyph = "↵" as NSString
        let newlineSize = newlineGlyph.size(withAttributes: markerAttrs)
        let crSize = crGlyph.size(withAttributes: markerAttrs)

        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let end = min(NSMaxRange(charRange), ns.length)
        let numGlyphs = layoutManager.numberOfGlyphs
        let dotSize = max(2.0, min(3.0, editorFont.pointSize * 0.16))

        markerColor.setFill()
        markerColor.setStroke()

        var i = charRange.location
        while i < end {
            let ch = ns.character(at: i)
            if ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D {
                let gIndex = layoutManager.glyphIndexForCharacter(at: i)
                guard gIndex < numGlyphs else { i += 1; continue }
                let loc = layoutManager.location(forGlyphAt: gIndex)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: gIndex, effectiveRange: nil)
                let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: gIndex, length: 1), in: textContainer)
                let baseY = origin.y + fragment.origin.y
                let baselineY = baseY + fragment.height + editorFont.descender - appliedBaselineOffset

                switch ch {
                case 0x20: // Space -> small crisp dot
                    let cx = origin.x + rect.midX
                    let cy = baselineY - editorFont.xHeight * 0.5
                    let dotRect = NSRect(x: cx - dotSize / 2, y: cy - dotSize / 2, width: dotSize, height: dotSize)
                    if dotRect.intersects(dirtyRect) {
                        NSBezierPath(ovalIn: dotRect).fill()
                    }
                case 0x09: // Tab -> thin arrow
                    let startX = origin.x + loc.x + 2
                    let endX = origin.x + rect.maxX - 2
                    let y = baselineY - editorFont.xHeight * 0.45
                    if endX > startX + 3 {
                        let path = NSBezierPath()
                        path.lineWidth = 1.0
                        path.move(to: NSPoint(x: startX, y: y))
                        path.line(to: NSPoint(x: endX, y: y))
                        path.move(to: NSPoint(x: endX - 3, y: y - 2.5))
                        path.line(to: NSPoint(x: endX, y: y))
                        path.line(to: NSPoint(x: endX - 3, y: y + 2.5))
                        if path.bounds.insetBy(dx: -1, dy: -1).intersects(dirtyRect) {
                            path.stroke()
                        }
                    }
                case 0x0A: // LF -> ¬
                    let drawPoint = NSPoint(
                        x: origin.x + loc.x + 1,
                        y: baselineY - markerFont.ascender
                    )
                    if NSRect(origin: drawPoint, size: newlineSize).intersects(dirtyRect) {
                        newlineGlyph.draw(at: drawPoint, withAttributes: markerAttrs)
                    }
                case 0x0D: // CR -> ↵
                    let drawPoint = NSPoint(
                        x: origin.x + loc.x + 1,
                        y: baselineY - markerFont.ascender
                    )
                    if NSRect(origin: drawPoint, size: crSize).intersects(dirtyRect) {
                        crGlyph.draw(at: drawPoint, withAttributes: markerAttrs)
                    }
                default:
                    break
                }
            }
            i += 1
        }
    }
}

struct EditorView: NSViewRepresentable {
    @ObservedObject var tab: TabDocument
    let fontSize: CGFloat
    let fontName: String
    let lineHeightMultiple: CGFloat
    let tabWidth: Int
    let useSpacesForTab: Bool
    let wordWrap: Bool
    let lineNumbers: Bool
    let showInvisibles: Bool
    let syntaxEnabled: Bool
    let onContentChanged: () -> Void
    let onCursorChanged: (NSRange) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container, coordinator: context.coordinator)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        context.coordinator.parent = self
        attach(to: container, coordinator: context.coordinator)
    }

    /// Показывает в контейнере редактор активной вкладки, создавая его при первом обращении.
    private func attach(to container: NSView, coordinator: Coordinator) {
        let isNew = tab.editorView == nil
        let scrollView = tab.editorView ?? makeEditor()
        tab.editorView = scrollView
        guard let textView = scrollView.documentView as? FastPadTextView else { return }

        textView.delegate = coordinator
        textView.tabWidth = tabWidth
        textView.useSpacesForTab = useSpacesForTab
        textView.showInvisibles = showInvisibles

        let swapped = scrollView.superview !== container
        if swapped {
            container.subviews.forEach { $0.removeFromSuperview() }
            scrollView.frame = container.bounds
            scrollView.autoresizingMask = [.width, .height]
            container.addSubview(scrollView)
            coordinator.observeScrolling(of: scrollView)
        }
        applyWordWrap(to: scrollView, textView: textView)
        if scrollView.rulersVisible != lineNumbers { scrollView.rulersVisible = lineNumbers }
        if textView.showInvisibles != showInvisibles {
            textView.showInvisibles = showInvisibles
            textView.needsDisplay = true
        }

        let highlightFormat = syntaxEnabled ? tab.format : .plainText
        var needsHighlight = swapped || textView.highlightedFormat != highlightFormat
        let key = TypographyKey(fontName: fontName, fontSize: fontSize, lineHeightMultiple: lineHeightMultiple, tabWidth: tabWidth)

        if isNew {
            coordinator.isProgrammaticUpdate = true
            textView.string = tab.content
            textView.invalidateLineIndex()
            coordinator.applyTypography(to: textView, key: key)
            let range = coordinator.clampedRange(location: tab.cursorLocation, length: tab.cursorLength, in: tab.content)
            textView.setSelectedRange(range)
            coordinator.isProgrammaticUpdate = false
            DispatchQueue.main.async { textView.scrollRangeToVisible(range) }
        } else if !coordinator.isEditingFromTextView && textView.syncedRevision != tab.revision && textView.string != tab.content {
            // Форматирование или изменение снаружи: заменяем так, чтобы это можно было отменить.
            coordinator.replaceText(of: textView, with: tab.content)
            coordinator.applyTypography(to: textView, key: key)
            textView.setSelectedRange(coordinator.clampedRange(location: tab.cursorLocation, length: 0, in: tab.content))
            needsHighlight = true
        }
        textView.syncedRevision = tab.revision
        if textView.lastTypography != key {
            coordinator.applyTypography(to: textView, key: key)
        }

        if needsHighlight {
            textView.highlightedFormat = highlightFormat
            DispatchQueue.main.async {
                SyntaxHighlighter.highlight(textView: textView, format: textView.highlightedFormat ?? .plainText)
                textView.needsDisplay = true
                textView.lineNumberRuler?.needsDisplay = true
            }
        }
        if swapped {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                textView.lineNumberRuler?.needsDisplay = true
            }
        }
    }

    private func applyWordWrap(to scrollView: NSScrollView, textView: FastPadTextView) {
        guard let container = textView.textContainer else { return }
        if textView.appliedWordWrap == wordWrap { return }
        textView.appliedWordWrap = wordWrap
        if wordWrap {
            container.widthTracksTextView = true
            container.containerSize = NSSize(width: max(1, scrollView.contentSize.width), height: CGFloat.greatestFiniteMagnitude)
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            scrollView.hasHorizontalScroller = false
            textView.frame.size.width = max(1, scrollView.contentSize.width)
        } else {
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            textView.isHorizontallyResizable = true
            textView.autoresizingMask = []
            scrollView.hasHorizontalScroller = true
        }
        textView.needsDisplay = true
        textView.lineNumberRuler?.needsDisplay = true
    }

    private func makeEditor() -> NSScrollView {
        // Явный TextKit 1 стек гарантирует стабильный NSLayoutManager на macOS 13+
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        // Раскладывать только нужную часть текста, а не весь файл.
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = FastPadTextView(frame: .zero, textContainer: textContainer)
        textStorage.delegate = textView
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.tabWidth = tabWidth
        textView.useSpacesForTab = useSpacesForTab
        textView.showInvisibles = showInvisibles

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.automaticallyAdjustsContentInsets = false

        let ruler = LineNumberRulerView(scrollView: scrollView, textView: textView)
        textView.lineNumberRuler = ruler
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        return scrollView
    }

    struct TypographyKey: Equatable {
        let fontName: String
        let fontSize: CGFloat
        let lineHeightMultiple: CGFloat
        let tabWidth: Int
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditorView
        var isEditingFromTextView = false
        var isProgrammaticUpdate = false
        private var highlightWorkItem: DispatchWorkItem?
        private var contentSyncWorkItem: DispatchWorkItem?
        private var scrollObserver: NSObjectProtocol?
        private static let largeDocumentThreshold = 500_000

        init(_ parent: EditorView) {
            self.parent = parent
        }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            parent.tab.undoManager
        }

        /// Подсвечивается только видимая часть, поэтому при прокрутке подсвечиваем заново.
        func observeScrolling(of scrollView: NSScrollView) {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self, weak scrollView] _ in
                MainActor.assumeIsolated {
                    guard let textView = scrollView?.documentView as? FastPadTextView else { return }
                    self?.scheduleHighlight(for: textView, delay: 0.05)
                    textView.lineNumberRuler?.needsDisplay = true
                }
            }
        }

        func replaceText(of textView: NSTextView, with text: String) {
            guard let storage = textView.textStorage else { return }
            let fullRange = NSRange(location: 0, length: storage.length)
            isProgrammaticUpdate = true
            textView.breakUndoCoalescing()
            if textView.shouldChangeText(in: fullRange, replacementString: text) {
                storage.replaceCharacters(in: fullRange, with: text)
                textView.didChangeText()
            }
            textView.breakUndoCoalescing()
            isProgrammaticUpdate = false
            if let fast = textView as? FastPadTextView {
                fast.clearExtraSelections()
                fast.invalidateLineIndex()
                fast.lineNumberRuler?.needsDisplay = true
                fast.needsDisplay = true
            }
        }

        func applyTypography(to textView: FastPadTextView, key: TypographyKey) {
            let font = EditorFont.resolve(name: key.fontName, size: key.fontSize)
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
            let naturalLineHeight = font.ascender - font.descender + font.leading
            let targetLineHeight = ceil(naturalLineHeight * key.lineHeightMultiple)
            let baselineOffset = max(0, (targetLineHeight - naturalLineHeight) / 2)

            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.minimumLineHeight = targetLineHeight
            paragraphStyle.maximumLineHeight = targetLineHeight
            paragraphStyle.defaultTabInterval = max(8, spaceWidth * CGFloat(key.tabWidth))
            paragraphStyle.tabStops = []

            textView.font = font
            textView.appliedBaselineOffset = baselineOffset
            textView.defaultParagraphStyle = paragraphStyle
            textView.typingAttributes = [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraphStyle,
                .baselineOffset: baselineOffset
            ]

            if let storage = textView.textStorage, storage.length > 0 {
                let savedSelection = textView.selectedRange()
                let fullRange = NSRange(location: 0, length: storage.length)
                storage.beginEditing()
                storage.addAttribute(.font, value: font, range: fullRange)
                storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: fullRange)
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
                storage.addAttribute(.baselineOffset, value: baselineOffset, range: fullRange)
                storage.endEditing()
                textView.setSelectedRange(savedSelection)
            }
            textView.lastTypography = key
            textView.lineNumberRuler?.needsDisplay = true
            textView.needsDisplay = true
        }

        func clampedRange(location: Int, length: Int, in text: String) -> NSRange {
            let maxLen = (text as NSString).length
            let safeLoc = min(max(0, location), maxLen)
            let safeLen = min(max(0, length), maxLen - safeLoc)
            return NSRange(location: safeLoc, length: safeLen)
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? FastPadTextView else { return }

            let length = textView.textStorage?.length ?? 0
            if length > Self.largeDocumentThreshold {
                // В очень больших файлах не копируем весь текст на каждое нажатие.
                let tab = parent.tab
                tab.syncContentFromEditor = { [weak self, weak textView, weak tab] in
                    guard let self, let textView, let tab else { return }
                    self.contentSyncWorkItem?.cancel()
                    self.contentSyncWorkItem = nil
                    self.syncFullContent(from: textView, into: tab)
                }
                if tab.fileURL != nil { tab.isDirty = true }
                tab.updatedAt = Date()
                contentSyncWorkItem?.cancel()
                let syncItem = DispatchWorkItem { [weak self, weak textView, weak tab] in
                    guard let self, let textView, let tab else { return }
                    self.syncFullContent(from: textView, into: tab)
                    self.parent.onContentChanged()
                }
                contentSyncWorkItem = syncItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: syncItem)
                scheduleHighlight(for: textView, delay: 0)
                return
            }

            syncFullContent(from: textView, into: parent.tab)
            parent.onContentChanged()
            scheduleHighlight(for: textView, delay: 0)
        }

        private func syncFullContent(from textView: FastPadTextView, into tab: TabDocument) {
            isEditingFromTextView = true
            // Строка из NSTextView лениво мостится из NSString, и любой проход по ней очень медленный.
            // Через Data получается родная UTF-8 строка.
            let data = textView.textStorage?.mutableString.data(using: String.Encoding.utf8.rawValue) ?? Data()
            tab.content = String(decoding: data, as: UTF8.self)
            textView.syncedRevision = tab.revision
            tab.syncContentFromEditor = nil
            isEditingFromTextView = false

            if !textView.isApplyingMultiEdit {
                textView.clearExtraSelections()
            }
            textView.needsDisplay = true
            textView.lineNumberRuler?.needsDisplay = true
            scheduleHighlight(for: textView, delay: 0)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? FastPadTextView else { return }
            if !textView.isMultiCursorChange && !textView.isApplyingMultiEdit {
                if let expected = textView.expectedMultiPrimary, NSEqualRanges(textView.selectedRange(), expected) {
                    // Это наша же установка курсоров мультикурсора.
                } else if !textView.extraSelections.isEmpty {
                    textView.clearExtraSelections()
                }
            }
            parent.onCursorChanged(textView.selectedRange())
            textView.needsDisplay = true
            textView.lineNumberRuler?.needsDisplay = true
        }

        private func scheduleHighlight(for textView: FastPadTextView, delay: TimeInterval) {
            highlightWorkItem?.cancel()
            let item = DispatchWorkItem { [weak textView] in
                guard let textView else { return }
                SyntaxHighlighter.highlight(textView: textView, format: textView.highlightedFormat ?? .plainText)
            }
            highlightWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }
}
