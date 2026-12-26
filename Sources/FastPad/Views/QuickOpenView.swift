import SwiftUI
import AppKit

struct QuickOpenView: View {
    @EnvironmentObject private var session: SessionManager
    @Binding var isPresented: Bool
    @State private var query = ""
    @FocusState private var isFocused: Bool

    private var items: [QuickOpenItem] {
        TabSearch.quickOpen(tabs: session.tabs, recentFiles: session.recentFiles, query: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField(L10n.tr("Quick open tabs and recent files…", "Быстрый переход по вкладкам и недавним файлам…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($isFocused)
                    .onSubmit {
                        if let first = items.first { select(first) }
                    }
                    .onExitCommand { isPresented = false }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if items.isEmpty {
                        Text(L10n.tr("Nothing found", "Ничего не найдено"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        ForEach(items) { item in
                            Button { select(item) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isRecent(item) ? "clock" : "doc.text")
                                        .foregroundColor(.secondary)
                                        .frame(width: 16)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1)
                                        if let subtitle = item.subtitle, !subtitle.isEmpty {
                                            Text(subtitle)
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 520)
        .background(.regularMaterial)
        .cornerRadius(10)
        .shadow(radius: 16)
        .onAppear { isFocused = true }
    }

    private func isRecent(_ item: QuickOpenItem) -> Bool {
        if case .recent = item { return true }
        return false
    }

    private func select(_ item: QuickOpenItem) {
        switch item {
        case .tab(let tab, _):
            session.activeTabID = tab.id
        case .recent(let url):
            session.openFiles(urls: [url])
        }
        isPresented = false
    }
}

struct SearchAllView: View {
    @EnvironmentObject private var session: SessionManager
    @Binding var isPresented: Bool
    @State private var query = ""
    @FocusState private var isFocused: Bool

    private var groups: [TabSearchGroup] {
        TabSearch.searchAll(tabs: session.tabs, query: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundColor(.secondary)
                TextField(L10n.tr("Find in all tabs…", "Поиск по всем вкладкам…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($isFocused)
                    .onExitCommand { isPresented = false }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(L10n.tr("Type to search all open tabs", "Введите текст для поиска по всем открытым вкладкам"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else if groups.isEmpty {
                        Text(L10n.tr("No matches found", "Совпадений не найдено"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(group.tab.title) (\(group.matches.count))")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.top, 4)

                                ForEach(group.matches) { match in
                                    Button { jump(to: match, in: group.tab) } label: {
                                        HStack(spacing: 8) {
                                            Text(":\(match.line)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(.accentColor)
                                                .frame(width: 44, alignment: .trailing)
                                            Text(match.preview)
                                                .font(.system(size: 12, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 4)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 360)
        }
        .frame(width: 560)
        .background(.regularMaterial)
        .cornerRadius(10)
        .shadow(radius: 16)
        .onAppear { isFocused = true }
    }

    private func jump(to match: TabSearchMatch, in tab: TabDocument) {
        session.activeTabID = tab.id
        tab.cursorLocation = match.range.location
        tab.cursorLength = match.range.length
        isPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if let textView = tab.editorView?.documentView as? NSTextView {
                let len = (textView.string as NSString).length
                let safeLoc = min(match.range.location, len)
                let safeLen = min(match.range.length, max(0, len - safeLoc))
                let range = NSRange(location: safeLoc, length: safeLen)
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
                textView.window?.makeFirstResponder(textView)
            }
        }
    }
}
