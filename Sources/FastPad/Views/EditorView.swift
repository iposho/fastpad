import SwiftUI
import AppKit

final class FastPadTextView: NSTextView {
    var tabWidth: Int = 4
    var useSpacesForTab: Bool = true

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
}

struct EditorView: NSViewRepresentable {
    @ObservedObject var tab: TabDocument
    let fontSize: CGFloat
    let fontName: String
    let lineHeightMultiple: CGFloat
    let tabWidth: Int
    let useSpacesForTab: Bool
    let onContentChanged: () -> Void
    let onCursorChanged: (NSRange) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        // Явный TextKit 1 стек гарантирует стабильный NSLayoutManager на macOS 13+
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = FastPadTextView(frame: .zero, textContainer: textContainer)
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
        let font = EditorFont.resolve(name: fontName, size: fontSize)
        textView.font = font
        textView.delegate = context.coordinator

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        context.coordinator.textView = textView
        context.coordinator.applyTypography(to: textView, fontName: fontName, fontSize: fontSize, lineHeightMultiple: lineHeightMultiple, tabWidth: tabWidth)
        context.coordinator.loadTab(tab, into: textView, fontName: fontName, fontSize: fontSize, lineHeightMultiple: lineHeightMultiple, tabWidth: tabWidth)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        textView.tabWidth = tabWidth
        textView.useSpacesForTab = useSpacesForTab

        let styleKey = TypographyKey(
            fontName: fontName,
            fontSize: fontSize,
            lineHeightMultiple: lineHeightMultiple,
            tabWidth: tabWidth
        )
        if context.coordinator.lastTypography != styleKey {
            context.coordinator.applyTypography(
                to: textView,
                fontName: fontName,
                fontSize: fontSize,
                lineHeightMultiple: lineHeightMultiple,
                tabWidth: tabWidth
            )
        }

        if context.coordinator.loadedTabID != tab.id {
            context.coordinator.loadTab(
                tab,
                into: textView,
                fontName: fontName,
                fontSize: fontSize,
                lineHeightMultiple: lineHeightMultiple,
                tabWidth: tabWidth
            )
            return
        }

        if !context.coordinator.isEditingFromTextView && textView.string != tab.content {
            context.coordinator.isProgrammaticUpdate = true
            textView.string = tab.content
            context.coordinator.applyTypography(
                to: textView,
                fontName: fontName,
                fontSize: fontSize,
                lineHeightMultiple: lineHeightMultiple,
                tabWidth: tabWidth
            )
            let clampedRange = context.coordinator.clampedRange(
                location: tab.cursorLocation,
                length: tab.cursorLength,
                in: tab.content
            )
            textView.setSelectedRange(clampedRange)
            context.coordinator.isProgrammaticUpdate = false
            SyntaxHighlighter.highlight(textView: textView, format: tab.format)
            return
        }

        if context.coordinator.loadedFormat != tab.format {
            context.coordinator.loadedFormat = tab.format
            SyntaxHighlighter.highlight(textView: textView, format: tab.format)
        }
    }

    struct TypographyKey: Equatable {
        let fontName: String
        let fontSize: CGFloat
        let lineHeightMultiple: CGFloat
        let tabWidth: Int
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditorView
        weak var textView: FastPadTextView?
        var loadedTabID: UUID?
        var loadedFormat: DocumentFormat?
        var lastTypography: TypographyKey?
        var isEditingFromTextView = false
        var isProgrammaticUpdate = false
        private var highlightWorkItem: DispatchWorkItem?

        init(_ parent: EditorView) {
            self.parent = parent
        }

        func applyTypography(
            to textView: FastPadTextView,
            fontName: String,
            fontSize: CGFloat,
            lineHeightMultiple: CGFloat,
            tabWidth: Int
        ) {
            let font = EditorFont.resolve(name: fontName, size: fontSize)
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
            let tabInterval = max(8, spaceWidth * CGFloat(tabWidth))

            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineHeightMultiple = lineHeightMultiple
            paragraphStyle.defaultTabInterval = tabInterval
            paragraphStyle.tabStops = []

            textView.font = font
            textView.defaultParagraphStyle = paragraphStyle
            textView.typingAttributes = [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraphStyle
            ]

            if let storage = textView.textStorage, storage.length > 0 {
                let savedSelection = textView.selectedRange()
                let fullRange = NSRange(location: 0, length: storage.length)
                storage.beginEditing()
                storage.addAttribute(.font, value: font, range: fullRange)
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
                storage.endEditing()
                textView.setSelectedRange(savedSelection)
            }

            lastTypography = TypographyKey(
                fontName: fontName,
                fontSize: fontSize,
                lineHeightMultiple: lineHeightMultiple,
                tabWidth: tabWidth
            )
        }

        @MainActor
        func loadTab(
            _ tab: TabDocument,
            into textView: FastPadTextView,
            fontName: String,
            fontSize: CGFloat,
            lineHeightMultiple: CGFloat,
            tabWidth: Int
        ) {
            isProgrammaticUpdate = true
            loadedTabID = tab.id
            loadedFormat = tab.format

            textView.string = tab.content
            applyTypography(
                to: textView,
                fontName: fontName,
                fontSize: fontSize,
                lineHeightMultiple: lineHeightMultiple,
                tabWidth: tabWidth
            )
            textView.undoManager?.removeAllActions()

            let range = clampedRange(
                location: tab.cursorLocation,
                length: tab.cursorLength,
                in: tab.content
            )
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            isProgrammaticUpdate = false

            SyntaxHighlighter.highlight(textView: textView, format: tab.format)

            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }

        func clampedRange(location: Int, length: Int, in text: String) -> NSRange {
            let maxLen = (text as NSString).length
            let safeLoc = min(max(0, location), maxLen)
            let safeLen = min(max(0, length), maxLen - safeLoc)
            return NSRange(location: safeLoc, length: safeLen)
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? NSTextView else { return }

            isEditingFromTextView = true
            parent.tab.content = textView.string
            parent.onContentChanged()
            isEditingFromTextView = false

            scheduleHighlight(for: textView, format: parent.tab.format)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? NSTextView else { return }
            parent.onCursorChanged(textView.selectedRange())
        }

        private func scheduleHighlight(for textView: NSTextView, format: DocumentFormat) {
            highlightWorkItem?.cancel()
            let isLarge = textView.string.count > 40_000
            if !isLarge {
                SyntaxHighlighter.highlight(textView: textView, format: format)
                return
            }
            let item = DispatchWorkItem { [weak textView] in
                guard let textView else { return }
                SyntaxHighlighter.highlight(textView: textView, format: format)
            }
            highlightWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
        }
    }
}
