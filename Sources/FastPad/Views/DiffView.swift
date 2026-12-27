import SwiftUI
import AppKit

@MainActor
final class DiffWindowController {
    static let shared = DiffWindowController()
    private var window: NSWindow?

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(
            rootView: DiffView().environmentObject(SessionManager.shared)
        )
        let win = NSWindow(contentViewController: hosting)
        win.title = L10n.tr("Compare Tabs", "Сравнение вкладок")
        win.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        win.setContentSize(NSSize(width: 960, height: 600))
        win.minSize = NSSize(width: 640, height: 360)
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }
}

struct DiffView: View {
    @EnvironmentObject private var session: SessionManager
    @State private var leftID: UUID?
    @State private var rightID: UUID?
    @State private var changesOnly: Bool = false

    private var leftTab: TabDocument? {
        session.tabs.first(where: { $0.id == leftID })
    }

    private var rightTab: TabDocument? {
        session.tabs.first(where: { $0.id == rightID })
    }

    private var diffResult: DiffResult? {
        guard let leftTab, let rightTab else { return nil }
        return TextDiff.compare(left: leftTab.content, right: rightTab.content)
    }

    private var displayedRows: [DiffRow] {
        guard let diffResult else { return [] }
        return changesOnly ? TextDiff.filterChangesOnly(diffResult.rows) : diffResult.rows
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .onAppear { ensureSelection() }
        .onChange(of: session.tabs.map(\.id)) { _ in ensureSelection() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Picker(L10n.tr("Left", "Слева"), selection: $leftID) {
                ForEach(session.tabs) { tab in
                    Text(tab.title).tag(Optional(tab.id))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 260)

            Button {
                let tmp = leftID
                leftID = rightID
                rightID = tmp
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderless)
            .help(L10n.tr("Swap tabs", "Поменять вкладки местами"))
            .disabled(session.tabs.count < 2)

            Picker(L10n.tr("Right", "Справа"), selection: $rightID) {
                ForEach(session.tabs) { tab in
                    Text(tab.title).tag(Optional(tab.id))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 260)

            Spacer(minLength: 12)

            if let result = diffResult {
                summaryBadge(for: result)
            }

            Toggle(L10n.tr("Changes only", "Только изменения"), isOn: $changesOnly)
                .toggleStyle(.checkbox)
                .disabled(diffResult?.isIdentical == true || diffResult?.truncated == true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private func summaryBadge(for result: DiffResult) -> some View {
        if result.truncated {
            Text(L10n.tr("Too large to diff", "Слишком большой для сравнения"))
                .font(.caption)
                .foregroundColor(.orange)
        } else if result.isIdentical {
            Text(L10n.tr("Identical", "Совпадают"))
                .font(.caption)
                .foregroundColor(.secondary)
        } else {
            HStack(spacing: 8) {
                if result.addedCount > 0 {
                    Text("+\(result.addedCount)")
                        .foregroundColor(.green)
                }
                if result.removedCount > 0 {
                    Text("−\(result.removedCount)")
                        .foregroundColor(.red)
                }
                if result.changedCount > 0 {
                    Text("~\(result.changedCount)")
                        .foregroundColor(.orange)
                }
            }
            .font(.system(.caption, design: .monospaced).weight(.semibold))
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.tabs.count < 2 {
            VStack(spacing: 8) {
                Image(systemName: "square.split.2x1")
                    .font(.system(size: 28))
                    .foregroundColor(.secondary)
                Text(L10n.tr("Open a second tab to compare.", "Откройте вторую вкладку для сравнения."))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        } else if let result = diffResult, result.truncated {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28))
                    .foregroundColor(.orange)
                Text(L10n.tr("The difference is too large to display side by side.", "Разница слишком велика для отображения рядом."))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        } else {
            let font = Font(EditorFont.resolve(name: session.fontName, size: session.fontSize))
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(displayedRows) { row in
                        DiffRowView(row: row, font: font)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private func ensureSelection() {
        let ids = session.tabs.map(\.id)
        if leftID == nil || !ids.contains(leftID!) {
            leftID = session.activeTabID ?? ids.first
        }
        if rightID == nil || !ids.contains(rightID!) || rightID == leftID {
            rightID = ids.first(where: { $0 != leftID }) ?? leftID
        }
    }
}

private struct DiffRowView: View {
    let row: DiffRow
    let font: Font

    private var leftBackground: Color {
        switch row.kind {
        case .removed: return Color.red.opacity(0.14)
        case .changed: return Color.orange.opacity(0.14)
        case .added, .unchanged: return .clear
        }
    }

    private var rightBackground: Color {
        switch row.kind {
        case .added: return Color.green.opacity(0.14)
        case .changed: return Color.orange.opacity(0.14)
        case .removed, .unchanged: return .clear
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sideCell(lineNumber: row.leftLineNumber, text: row.leftText, background: leftBackground)
            Divider()
            sideCell(lineNumber: row.rightLineNumber, text: row.rightText, background: rightBackground)
        }
    }

    private func sideCell(lineNumber: Int?, text: String, background: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(lineNumber.map(String.init) ?? "")
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .trailing)
            Text(text.isEmpty ? " " : text)
                .font(font)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(background)
    }
}
