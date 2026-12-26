import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var session: SessionManager
    @State private var isDropTargeted = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if let tab = session.activeTab {
                if tab.format.supportsPreview || tab.format == .json || tab.fileURL != nil {
                    CompactToolbarView(tab: tab)
                }
                workspaceView(for: tab)
                StatusBarView(tab: tab)
            }
        }
        .toolbar {
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .navigation) {
                    TabBarView()
                        .environmentObject(session)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarSpacer(.flexible)

                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 4) {
                        toolbarActionButtons
                    }
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigation) {
                    TabBarView()
                        .environmentObject(session)
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    toolbarActionButtons
                }
            }
        }
        .onAppear {
            MainWindow.open = { openWindow(id: MainWindow.id) }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.accentColor, lineWidth: isDropTargeted ? 3 : 0)
                .padding(2)
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    @ViewBuilder
    private var toolbarActionButtons: some View {
        // SF Symbols сидят в кадре на разной высоте, поэтому часть значков подвинута до общей нижней линии.
        toolbarButton("folder", help: "Open File (⌘O)", nudge: 1) {
            session.openFilePanel()
        }
        toolbarButton("square.and.arrow.down", help: "Save (⌘S)", nudge: -1) {
            session.saveActiveTab()
        }
        toolbarButton(session.theme.iconName, help: "Theme: \(session.theme.displayName)") {
            session.cycleTheme()
        }
        toolbarButton("gearshape", help: "Settings (⌘,)") {
            SettingsWindowController.shared.show()
        }
    }

    private func toolbarButton(_ symbol: String, help: String, nudge: CGFloat = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .offset(y: nudge)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private func workspaceView(for tab: TabDocument) -> some View {
        let editor = EditorView(
            tab: tab,
            fontSize: session.fontSize,
            fontName: session.fontName,
            lineHeightMultiple: session.lineHeightMultiple,
            tabWidth: session.tabWidth,
            useSpacesForTab: session.useSpacesForTab,
            onContentChanged: { session.markContentChanged(for: tab) },
            onCursorChanged: { range in session.markCursorChanged(for: tab, range: range) }
        )

        if tab.format == .markdown {
            switch tab.viewMode {
            case .editor:
                editor
            case .preview:
                MarkdownPreviewView(markdown: tab.content, baseFontSize: session.fontSize)
            case .split:
                HSplitView {
                    editor.frame(minWidth: 260)
                    MarkdownPreviewView(markdown: tab.content, baseFontSize: session.fontSize)
                        .frame(minWidth: 260)
                }
            }
        } else if tab.format == .csv {
            switch tab.viewMode {
            case .editor:
                editor
            case .preview:
                CSVPreviewView(csvText: tab.content, fontSize: session.fontSize)
            case .split:
                HSplitView {
                    editor.frame(minWidth: 260)
                    CSVPreviewView(csvText: tab.content, fontSize: session.fontSize)
                        .frame(minWidth: 260)
                }
            }
        } else {
            editor
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in
                    session.openFiles(urls: [url])
                }
            }
        }
        return handled
    }
}

private struct CompactToolbarView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tab: TabDocument
    @State private var isHoveringPath = false
    @State private var didCopyPath = false

    var body: some View {
        HStack(spacing: 12) {
            if let path = tab.fileURL?.path {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                    didCopyPath = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        didCopyPath = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(path)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)

                        Image(systemName: didCopyPath ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundColor(didCopyPath ? .green : .secondary)
                            .opacity(didCopyPath || isHoveringPath ? 1 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringPath = $0 }
                .help("Copy file path")
            }

            if tab.format == .json {
                Button("Pretty Print") {
                    session.formatActiveJSON(minify: false)
                }
                .controlSize(.small)

                Button("Minify") {
                    session.formatActiveJSON(minify: true)
                }
                .controlSize(.small)
            }

            Spacer(minLength: 16)

            if tab.format.supportsPreview {
                HStack(spacing: 6) {
                    ForEach(ViewMode.allCases) { mode in
                        let isActive = tab.viewMode == mode
                        let icon = tab.format == .csv && mode == .preview ? "tablecells" : mode.iconName
                        let label = tab.format == .csv && mode == .preview ? "Table" : mode.displayName

                        Button {
                            session.setViewMode(mode, for: tab)
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                .foregroundColor(isActive ? .accentColor : .secondary)
                                .frame(width: 24, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(label)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(Divider(), alignment: .bottom)
    }
}
