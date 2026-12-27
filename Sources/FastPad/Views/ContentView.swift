import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var session: SessionManager
    @State private var isDropTargeted = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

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
        .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbarColorScheme(colorScheme, for: .windowToolbar)
        .onAppear {
            MainWindow.open = { openWindow(id: MainWindow.id) }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.accentColor, lineWidth: isDropTargeted ? 3 : 0)
                .padding(2)
        )
        .overlay {
            if session.showQuickOpen {
                Color.black.opacity(0.2)
                    .ignoresSafeArea()
                    .onTapGesture { session.showQuickOpen = false }
                QuickOpenView(isPresented: $session.showQuickOpen)
                    .environmentObject(session)
            } else if session.showSearchAll {
                Color.black.opacity(0.2)
                    .ignoresSafeArea()
                    .onTapGesture { session.showSearchAll = false }
                SearchAllView(isPresented: $session.showSearchAll)
                    .environmentObject(session)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    @ViewBuilder
    private var toolbarActionButtons: some View {
        // Значки выровнены по единой оптической высоте (~13 pt) и центру.
        toolbarButton("folder", help: L10n.tr("Open File (⌘O)", "Открыть файл (⌘O)"), size: 14.5) {
            session.openFilePanel()
        }
        toolbarButton("tray.and.arrow.down", help: L10n.tr("Save (⌘S)", "Сохранить (⌘S)"), size: 11.5) {
            session.saveActiveTab()
        }
        // Группы разделены воздухом вместо вертикальной черты: слева файл, справа приложение.
        toolbarButton(session.theme.iconName, help: L10n.tr("Theme: \(session.theme.displayName)", "Тема: \(session.theme.displayName)"), size: 13, nudge: 0.25) {
            session.cycleTheme()
        }
        .padding(.leading, 10)
        toolbarButton("gearshape", help: L10n.tr("Settings (⌘,)", "Настройки (⌘,)"), size: 12.5) {
            SettingsWindowController.shared.show()
        }
    }

    private func toolbarButton(_ symbol: String, help: String, size: CGFloat = 13, nudge: CGFloat = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundColor(.primary)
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
            useSpacesForTab: tab.format == .yaml || session.useSpacesForTab,
            wordWrap: session.wordWrap,
            lineNumbers: session.lineNumbers,
            showInvisibles: session.showInvisibles,
            syntaxEnabled: session.syntaxEnabled,
            onContentChanged: { session.markContentChanged(for: tab) },
            onCursorChanged: { range in session.markCursorChanged(for: tab, range: range) }
        )

        if tab.format == .markdown {
            switch tab.viewMode {
            case .editor:
                editor
            case .preview:
                MarkdownPreviewView(markdown: tab.content, baseFontSize: session.fontSize, directory: tab.fileURL?.deletingLastPathComponent())
            case .split:
                HSplitView {
                    editor.frame(minWidth: 260)
                    MarkdownPreviewView(markdown: tab.content, baseFontSize: session.fontSize, directory: tab.fileURL?.deletingLastPathComponent())
                        .frame(minWidth: 260)
                }
            }
        } else if tab.format == .csv {
            switch tab.viewMode {
            case .editor:
                editor
            case .preview:
                CSVPreviewView(csvText: tab.content, fontSize: session.fontSize).id(tab.id)
            case .split:
                HSplitView {
                    editor.frame(minWidth: 260)
                    CSVPreviewView(csvText: tab.content, fontSize: session.fontSize).id(tab.id)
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
                .help(L10n.tr("Copy file path", "Копировать путь к файлу"))
            }

            if tab.format == .json {
                Button(L10n.tr("Pretty Print", "Форматировать")) {
                    session.formatActiveJSON(minify: false)
                }
                .controlSize(.small)

                Button(L10n.tr("Minify", "Свернуть")) {
                    session.formatActiveJSON(minify: true)
                }
                .controlSize(.small)
            }

            Spacer(minLength: 16)

            if tab.format.supportsPreview {
                HStack(spacing: 4) {
                    ForEach(ViewMode.allCases) { mode in
                        let isActive = tab.viewMode == mode
                        let icon = tab.format == .csv && mode == .preview ? "tablecells" : mode.iconName
                        let label = tab.format == .csv && mode == .preview ? L10n.tr("Table", "Таблица") : mode.displayName

                        Button {
                            session.setViewMode(mode, for: tab)
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                                .foregroundColor(isActive ? .accentColor : .secondary)
                                .frame(width: 26, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isActive ? Color.primary.opacity(0.1) : .clear)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(label)
                    }
                }
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            }
        }
        .padding(.leading, 14)
        // Правый край как у тулбара, чтобы значки стояли колонками друг под другом.
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(Divider(), alignment: .bottom)
    }
}
