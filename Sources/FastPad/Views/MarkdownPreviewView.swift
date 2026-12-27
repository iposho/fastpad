import SwiftUI
import AppKit

struct MarkdownPreviewView: View {
    let markdown: String
    let baseFontSize: CGFloat
    var directory: URL? = nil

    var body: some View {
        MarkdownTextView(
            markdown: markdown,
            baseFontSize: baseFontSize,
            directory: directory
        )
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct MarkdownTextView: NSViewRepresentable {
    let markdown: String
    let baseFontSize: CGFloat
    let directory: URL?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.automaticallyAdjustsContentInsets = false

        let textView = PreviewTextView()
        textView.delegate = context.coordinator
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.usesFontPanel = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 20, height: 20)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.update(markdown: markdown, baseFontSize: baseFontSize, directory: directory, force: true)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.update(markdown: markdown, baseFontSize: baseFontSize, directory: directory)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: PreviewTextView?
        private var lastMarkdown: String?
        private var lastFontSize: CGFloat?
        private var lastDirectory: URL?
        private var codeBlocks: [Int: String] = [:]
        private var remoteImages: [Int: RemoteImageTarget] = [:]
        private var localTasks: [Task<Void, Never>] = []
        private var remoteTasks: [Task<Void, Never>] = []
        private var renderGeneration = 0

        struct RemoteImageTarget {
            let url: URL
            let alt: String
            let token: String
        }

        func update(markdown: String, baseFontSize: CGFloat, directory: URL?, force: Bool = false) {
            if !force && lastMarkdown == markdown && lastFontSize == baseFontSize && lastDirectory == directory {
                return
            }
            guard let textView else { return }

            let savedOrigin = textView.enclosingScrollView?.contentView.bounds.origin ?? .zero
            let savedSelection = textView.selectedRange()

            lastMarkdown = markdown
            lastFontSize = baseFontSize
            lastDirectory = directory
            renderGeneration += 1
            let generation = renderGeneration

            localTasks.forEach { $0.cancel() }
            localTasks.removeAll()
            remoteTasks.forEach { $0.cancel() }
            remoteTasks.removeAll()

            let blocks = MarkdownBlockParser.parse(markdown)
            let result = MarkdownAttributedBuilder.build(
                blocks: blocks,
                baseFontSize: baseFontSize,
                directory: directory
            )
            codeBlocks = result.codeBlocks
            remoteImages = result.remoteImages

            textView.textStorage?.setAttributedString(result.attributedString)

            if let storage = textView.textStorage, savedSelection.location != NSNotFound {
                let len = storage.length
                let loc = min(savedSelection.location, len)
                let length = min(savedSelection.length, len - loc)
                textView.setSelectedRange(NSRange(location: loc, length: length))
            }

            if !force, let clipView = textView.enclosingScrollView?.contentView {
                clipView.scroll(to: savedOrigin)
                textView.enclosingScrollView?.reflectScrolledClipView(clipView)
            }

            for pending in result.localImages {
                let task = Task.detached { [weak self] in
                    guard let directory = pending.directory, !pending.path.contains("://") else { return }
                    let url = URL(fileURLWithPath: pending.path.removingPercentEncoding ?? pending.path, relativeTo: directory)
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                          let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                          let image = NSImage(data: data),
                          !Task.isCancelled else { return }
                    await MainActor.run {
                        self?.replaceImageToken(pending.token, with: image, alt: pending.alt, generation: generation)
                    }
                }
                localTasks.append(task)
            }
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) else {
                return false
            }
            if url.scheme == "fastpad-copy",
               let index = Int(url.host ?? ""),
               let code = codeBlocks[index] {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
                return true
            }
            if url.scheme == "fastpad-load-image",
               let index = Int(url.host ?? ""),
               let target = remoteImages.removeValue(forKey: index) {
                let generation = renderGeneration
                let task = Task { [weak self] in
                    guard let (data, _) = try? await URLSession.shared.data(from: target.url),
                          let image = NSImage(data: data),
                          !Task.isCancelled else { return }
                    await MainActor.run {
                        self?.replaceImageToken(target.token, with: image, alt: target.alt, generation: generation)
                    }
                }
                remoteTasks.append(task)
                return true
            }
            return false
        }

        private func replaceImageToken(_ token: String, with image: NSImage, alt: String, generation: Int) {
            guard generation == renderGeneration,
                  let textView,
                  let storage = textView.textStorage else { return }
            let fullRange = NSRange(location: 0, length: storage.length)
            var foundRange: NSRange?
            storage.enumerateAttribute(.fastpadImageToken, in: fullRange, options: []) { value, range, stop in
                if let str = value as? String, str == token {
                    foundRange = range
                    stop.pointee = true
                }
            }
            guard let range = foundRange else { return }

            let maxWidth = max(120, (textView.textContainer?.containerSize.width ?? 600) - 8)
            let size = image.size
            let scaledSize: NSSize
            if size.width > maxWidth, size.width > 0 {
                let scale = maxWidth / size.width
                scaledSize = NSSize(width: size.width * scale, height: size.height * scale)
            } else {
                scaledSize = size
            }

            let attachment = NSTextAttachment()
            let cell = NSTextAttachmentCell(imageCell: image)
            attachment.attachmentCell = cell
            attachment.bounds = NSRect(origin: .zero, size: scaledSize)
            let imageAttr = NSMutableAttributedString(attachment: attachment)
            imageAttr.addAttribute(.toolTip, value: alt, range: NSRange(location: 0, length: imageAttr.length))
            imageAttr.addAttribute(.fastpadImageToken, value: token, range: NSRange(location: 0, length: imageAttr.length))

            let savedSelection = textView.selectedRange()
            storage.beginEditing()
            storage.replaceCharacters(in: range, with: imageAttr)
            storage.endEditing()

            if savedSelection.location != NSNotFound {
                let len = storage.length
                let loc = min(savedSelection.location, len)
                let length = min(savedSelection.length, len - loc)
                textView.setSelectedRange(NSRange(location: loc, length: length))
            }
        }
    }
}

private final class PreviewTextView: NSTextView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

private extension NSAttributedString.Key {
    static let fastpadImageToken = NSAttributedString.Key("fastpadImageToken")
}

private enum MarkdownAttributedBuilder {
    struct LocalImageRequest {
        let alt: String
        let path: String
        let directory: URL?
        let token: String
    }

    struct Result {
        let attributedString: NSAttributedString
        let codeBlocks: [Int: String]
        let remoteImages: [Int: MarkdownTextView.Coordinator.RemoteImageTarget]
        let localImages: [LocalImageRequest]
    }

    static func build(
        blocks: [MarkdownBlock],
        baseFontSize: CGFloat,
        directory: URL?
    ) -> Result {
        let output = NSMutableAttributedString()
        var codeBlocks: [Int: String] = [:]
        var remoteImages: [Int: MarkdownTextView.Coordinator.RemoteImageTarget] = [:]
        var localImages: [LocalImageRequest] = []
        var imageCounter = 0

        if blocks.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: italicFont(size: baseFontSize + 1),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            return Result(
                attributedString: NSAttributedString(string: L10n.tr("Empty document", "Пустой документ"), attributes: attrs),
                codeBlocks: [:],
                remoteImages: [:],
                localImages: []
            )
        }

        for (index, block) in blocks.enumerated() {
            let isLast = index == blocks.count - 1
            let spacingAfter: CGFloat = isLast ? 0 : 12

            switch block.kind {
            case .heading(let level, let text):
                let size = headingSize(for: level, baseFontSize: baseFontSize)
                let font = NSFont.systemFont(ofSize: size, weight: .semibold)
                let content = inlineAttributed(text, baseFont: font, color: .labelColor)
                let paragraph = NSMutableParagraphStyle()
                paragraph.paragraphSpacingBefore = level == 1 ? 6 : 2
                paragraph.paragraphSpacing = spacingAfter
                if level <= 2 {
                    let table = NSTextTable()
                    table.numberOfColumns = 1
                    table.setContentWidth(100, type: .percentageValueType)
                    let cell = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
                    cell.setWidth(0, type: .absoluteValueType, for: .border)
                    cell.setWidth(0.5, type: .absoluteValueType, for: .border, edge: .maxY)
                    cell.setBorderColor(NSColor.separatorColor.withAlphaComponent(0.6), for: .maxY)
                    cell.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxY)
                    cell.setWidth(spacingAfter, type: .absoluteValueType, for: .margin, edge: .maxY)
                    cell.setWidth(level == 1 ? 6 : 2, type: .absoluteValueType, for: .margin, edge: .minY)
                    paragraph.textBlocks = [cell]
                    paragraph.paragraphSpacingBefore = 0
                    paragraph.paragraphSpacing = 0
                }
                content.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: content.length))
                content.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(content)

            case .paragraph(let text):
                let font = NSFont.systemFont(ofSize: baseFontSize + 1)
                let content = inlineAttributed(text, baseFont: font, color: .labelColor)
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = 4
                paragraph.paragraphSpacing = spacingAfter
                content.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: content.length))
                content.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(content)

            case .codeBlock(let language, let code):
                let codeIndex = block.id
                codeBlocks[codeIndex] = code

                let table = NSTextTable()
                table.numberOfColumns = 1
                table.collapsesBorders = true
                table.setContentWidth(100, type: .percentageValueType)

                let borderColor = NSColor.labelColor.withAlphaComponent(0.12)

                // Header row
                let headerBlock = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
                headerBlock.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05)
                headerBlock.setWidth(1, type: .absoluteValueType, for: .border)
                headerBlock.setBorderColor(borderColor)
                headerBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
                headerBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .maxX)
                headerBlock.setWidth(6, type: .absoluteValueType, for: .padding, edge: .minY)
                headerBlock.setWidth(6, type: .absoluteValueType, for: .padding, edge: .maxY)

                let headerPara = NSMutableParagraphStyle()
                headerPara.textBlocks = [headerBlock]
                let rightTab = NSTextTab(textAlignment: .right, location: 10000, options: [:])
                headerPara.tabStops = [rightTab]

                let langLabel = language.isEmpty ? L10n.tr("code", "код") : language
                let captionFont = NSFont.monospacedSystemFont(ofSize: max(10, baseFontSize - 2), weight: .regular)
                let header = NSMutableAttributedString(
                    string: langLabel + "\t",
                    attributes: [
                        .font: captionFont,
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: headerPara
                    ]
                )
                if let copyURL = URL(string: "fastpad-copy://\(codeIndex)") {
                    if let icon = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: L10n.tr("Copy code", "Копировать код")) {
                        let tinted = icon.copy() as? NSImage ?? icon
                        tinted.size = NSSize(width: 12, height: 12)
                        let attachment = NSTextAttachment()
                        attachment.image = tinted
                        attachment.bounds = NSRect(x: 0, y: -2, width: 12, height: 12)
                        let copyAttr = NSMutableAttributedString(attachment: attachment)
                        copyAttr.addAttributes([
                            .link: copyURL,
                            .toolTip: L10n.tr("Copy code", "Копировать код"),
                            .paragraphStyle: headerPara
                        ], range: NSRange(location: 0, length: copyAttr.length))
                        header.append(copyAttr)
                    } else {
                        header.append(NSAttributedString(string: L10n.tr("Copy", "Копировать"), attributes: [
                            .font: captionFont,
                            .link: copyURL,
                            .paragraphStyle: headerPara
                        ]))
                    }
                }
                header.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: headerPara, .font: captionFont]))
                output.append(header)

                // Body row
                let bodyBlock = NSTextTableBlock(table: table, startingRow: 1, rowSpan: 1, startingColumn: 0, columnSpan: 1)
                bodyBlock.backgroundColor = NSColor.labelColor.withAlphaComponent(0.03)
                bodyBlock.setWidth(1, type: .absoluteValueType, for: .border)
                bodyBlock.setBorderColor(borderColor)
                bodyBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
                bodyBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .maxX)
                bodyBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minY)
                bodyBlock.setWidth(10, type: .absoluteValueType, for: .padding, edge: .maxY)
                bodyBlock.setWidth(spacingAfter, type: .absoluteValueType, for: .margin, edge: .maxY)

                let bodyPara = NSMutableParagraphStyle()
                bodyPara.textBlocks = [bodyBlock]
                bodyPara.lineSpacing = 2
                let codeFont = NSFont.monospacedSystemFont(ofSize: max(11, baseFontSize - 1), weight: .regular)
                let codeAttr = NSAttributedString(
                    string: code + "\n",
                    attributes: [
                        .font: codeFont,
                        .foregroundColor: NSColor.labelColor,
                        .paragraphStyle: bodyPara
                    ]
                )
                output.append(codeAttr)

            case .task(let checked, let text):
                let font = NSFont.systemFont(ofSize: baseFontSize + 1)
                let paragraph = NSMutableParagraphStyle()
                paragraph.headIndent = 22
                paragraph.firstLineHeadIndent = 0
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 22, options: [:])]
                paragraph.paragraphSpacing = spacingAfter

                let line = NSMutableAttributedString()
                let symbolName = checked ? "checkmark.square.fill" : "square"
                let label = checked ? L10n.tr("Completed", "Выполнено") : L10n.tr("Pending", "Не выполнено")
                if let icon = NSImage(systemSymbolName: symbolName, accessibilityDescription: label) {
                    let attachment = NSTextAttachment()
                    attachment.image = icon
                    attachment.bounds = NSRect(x: 0, y: -2, width: font.pointSize, height: font.pointSize)
                    line.append(NSAttributedString(attachment: attachment))
                    line.append(NSAttributedString(string: "\t", attributes: [.font: font]))
                } else {
                    line.append(NSAttributedString(string: (checked ? "☑" : "☐") + "\t", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
                }
                line.append(inlineAttributed(text, baseFont: font, color: .labelColor))
                line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
                line.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(line)

            case .table(let rows):
                guard let firstRow = rows.first, !firstRow.isEmpty else { continue }
                let colCount = firstRow.count
                let table = NSTextTable()
                table.numberOfColumns = colCount
                table.collapsesBorders = true
                table.setContentWidth(100, type: .percentageValueType)
                let borderColor = NSColor.separatorColor.withAlphaComponent(0.35)

                for rowIdx in rows.indices {
                    let isHeader = rowIdx == 0
                    let font = NSFont.systemFont(ofSize: baseFontSize, weight: isHeader ? .semibold : .regular)
                    let bgColor: NSColor = isHeader
                        ? NSColor.labelColor.withAlphaComponent(0.09)
                        : (rowIdx % 2 == 0 ? NSColor.labelColor.withAlphaComponent(0.04) : .clear)

                    for colIdx in 0..<colCount {
                        let cellText = colIdx < rows[rowIdx].count ? rows[rowIdx][colIdx] : ""
                        let cell = NSTextTableBlock(table: table, startingRow: rowIdx, rowSpan: 1, startingColumn: colIdx, columnSpan: 1)
                        cell.backgroundColor = bgColor
                        cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                        cell.setBorderColor(borderColor)
                        cell.setWidth(6, type: .absoluteValueType, for: .padding)
                        if rowIdx == rows.count - 1 {
                            cell.setWidth(spacingAfter, type: .absoluteValueType, for: .margin, edge: .maxY)
                        }

                        let para = NSMutableParagraphStyle()
                        para.textBlocks = [cell]
                        let cellAttr = inlineAttributed(cellText, baseFont: font, color: .labelColor)
                        cellAttr.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: cellAttr.length))
                        cellAttr.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: para, .font: font]))
                        output.append(cellAttr)
                    }
                }

            case .image(let alt, let path):
                let font = NSFont.systemFont(ofSize: baseFontSize)
                let paragraph = NSMutableParagraphStyle()
                paragraph.paragraphSpacing = spacingAfter
                let token = "img-\(imageCounter)"
                imageCounter += 1

                if let url = URL(string: path), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    let host = url.host ?? ""
                    let title = alt.isEmpty
                        ? L10n.tr("Load image from \(host)", "Загрузить картинку с \(host)")
                        : L10n.tr("Load image from \(host) · \(alt)", "Загрузить картинку с \(host) · \(alt)")
                    let idx = imageCounter
                    remoteImages[idx] = MarkdownTextView.Coordinator.RemoteImageTarget(url: url, alt: alt, token: token)
                    let attr = NSMutableAttributedString(string: title, attributes: [
                        .font: font,
                        .link: URL(string: "fastpad-load-image://\(idx)")!,
                        .paragraphStyle: paragraph,
                        .fastpadImageToken: token
                    ])
                    attr.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                    output.append(attr)
                } else {
                    localImages.append(LocalImageRequest(alt: alt, path: path, directory: directory, token: token))
                    let fallback = alt.isEmpty ? L10n.tr("Image unavailable", "Картинка недоступна") : alt
                    let attr = NSMutableAttributedString(string: fallback, attributes: [
                        .font: font,
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: paragraph,
                        .fastpadImageToken: token
                    ])
                    attr.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                    output.append(attr)
                }

            case .bulletItem(let text):
                let font = NSFont.systemFont(ofSize: baseFontSize + 1)
                let paragraph = NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = 8
                paragraph.headIndent = 22
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 22, options: [:])]
                paragraph.paragraphSpacing = spacingAfter

                let line = NSMutableAttributedString(
                    string: "•\t",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: baseFontSize + 1, weight: .bold),
                        .foregroundColor: NSColor.secondaryLabelColor
                    ]
                )
                line.append(inlineAttributed(text, baseFont: font, color: .labelColor))
                line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
                line.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(line)

            case .numberedItem(let number, let text):
                let font = NSFont.systemFont(ofSize: baseFontSize + 1)
                let marker = "\(number)."
                let indent = max(28, CGFloat(marker.count) * (baseFontSize * 0.65) + 16)
                let paragraph = NSMutableParagraphStyle()
                paragraph.firstLineHeadIndent = 8
                paragraph.headIndent = indent
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent, options: [:])]
                paragraph.paragraphSpacing = spacingAfter

                let line = NSMutableAttributedString(
                    string: "\(marker)\t",
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: baseFontSize + 1, weight: .regular),
                        .foregroundColor: NSColor.secondaryLabelColor
                    ]
                )
                line.append(inlineAttributed(text, baseFont: font, color: .labelColor))
                line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
                line.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(line)

            case .blockquote(let text):
                let font = NSFont.systemFont(ofSize: baseFontSize + 1)
                let table = NSTextTable()
                table.numberOfColumns = 1
                table.setContentWidth(100, type: .percentageValueType)
                let cell = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
                cell.setWidth(0, type: .absoluteValueType, for: .border)
                cell.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
                cell.setBorderColor(NSColor.controlAccentColor.withAlphaComponent(0.6), for: .minX)
                cell.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
                cell.setWidth(2, type: .absoluteValueType, for: .padding, edge: .minY)
                cell.setWidth(2, type: .absoluteValueType, for: .padding, edge: .maxY)
                cell.setWidth(spacingAfter, type: .absoluteValueType, for: .margin, edge: .maxY)

                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [cell]
                paragraph.lineSpacing = 3
                let content = inlineAttributed(text, baseFont: font, color: .secondaryLabelColor)
                content.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: content.length))
                content.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: paragraph, .font: font]))
                output.append(content)

            case .divider:
                let table = NSTextTable()
                table.numberOfColumns = 1
                table.setContentWidth(100, type: .percentageValueType)
                let cell = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
                cell.setWidth(0, type: .absoluteValueType, for: .border)
                cell.setWidth(0.5, type: .absoluteValueType, for: .border, edge: .minY)
                cell.setBorderColor(NSColor.separatorColor.withAlphaComponent(0.6), for: .minY)
                cell.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
                cell.setWidth(spacingAfter, type: .absoluteValueType, for: .margin, edge: .maxY)

                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [cell]
                let rule = NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 4),
                    .paragraphStyle: paragraph
                ])
                output.append(rule)
            }
        }

        return Result(
            attributedString: output,
            codeBlocks: codeBlocks,
            remoteImages: remoteImages,
            localImages: localImages
        )
    }

    private static func inlineAttributed(_ raw: String, baseFont: NSFont, color: NSColor) -> NSMutableAttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        guard let attributed = try? AttributedString(markdown: raw, options: options) else {
            return NSMutableAttributedString(string: raw, attributes: [.font: baseFont, .foregroundColor: color])
        }

        let result = NSMutableAttributedString()
        let fontManager = NSFontManager.shared

        for run in attributed.runs {
            let text = String(attributed[run.range].characters)
            var font = baseFont
            var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color]

            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    font = NSFont.monospacedSystemFont(ofSize: max(11, baseFont.pointSize - 1), weight: .regular)
                    attrs[.backgroundColor] = NSColor.labelColor.withAlphaComponent(0.06)
                } else {
                    if intent.contains(.stronglyEmphasized) {
                        font = fontManager.convert(font, toHaveTrait: .boldFontMask)
                    }
                    if intent.contains(.emphasized) {
                        font = fontManager.convert(font, toHaveTrait: .italicFontMask)
                    }
                }
                if intent.contains(.strikethrough) {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
            }

            if let link = run.link {
                attrs[.link] = link
            }
            attrs[.font] = font
            result.append(NSAttributedString(string: text, attributes: attrs))
        }
        return result
    }

    private static func italicFont(size: CGFloat) -> NSFont {
        NSFontManager.shared.convert(NSFont.systemFont(ofSize: size), toHaveTrait: .italicFontMask)
    }

    private static func headingSize(for level: Int, baseFontSize: CGFloat) -> CGFloat {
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
