import SwiftUI
import AppKit

final class FastPadTextView: NSTextView {
    var tabWidth: Int = 4
    var useSpacesForTab: Bool = true
    var lastTypography: EditorView.TypographyKey?
    var highlightedFormat: DocumentFormat?
    var syncedRevision = 0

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

        let swapped = scrollView.superview !== container
        if swapped {
            container.subviews.forEach { $0.removeFromSuperview() }
            scrollView.frame = container.bounds
            scrollView.autoresizingMask = [.width, .height]
            container.addSubview(scrollView)
            coordinator.observeScrolling(of: scrollView)
        }

        var needsHighlight = swapped || textView.highlightedFormat != tab.format
        let key = TypographyKey(fontName: fontName, fontSize: fontSize, lineHeightMultiple: lineHeightMultiple, tabWidth: tabWidth)

        if isNew {
            coordinator.isProgrammaticUpdate = true
            textView.string = tab.content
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
            textView.highlightedFormat = tab.format
            DispatchQueue.main.async {
                SyntaxHighlighter.highlight(textView: textView, format: textView.highlightedFormat ?? .plainText)
            }
        }
        if swapped {
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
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

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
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
        }

        func applyTypography(to textView: FastPadTextView, key: TypographyKey) {
            let font = EditorFont.resolve(name: key.fontName, size: key.fontSize)
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineHeightMultiple = key.lineHeightMultiple
            paragraphStyle.defaultTabInterval = max(8, spaceWidth * CGFloat(key.tabWidth))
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
                storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: fullRange)
                storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
                storage.endEditing()
                textView.setSelectedRange(savedSelection)
            }
            textView.lastTypography = key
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
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? NSTextView else { return }
            parent.onCursorChanged(textView.selectedRange())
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
