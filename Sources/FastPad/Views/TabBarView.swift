import SwiftUI
import AppKit

struct TabBarView: View {
    @EnvironmentObject private var session: SessionManager
    @State private var renamingTabID: UUID?
    @State private var draftTitle: String = ""
    @State private var draggedTabID: UUID?

    var body: some View {
        HStack(spacing: 2) {
            // Лента прокручивается, когда вкладок больше, чем влезает; активная вкладка всегда видна.
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(session.tabs) { tab in
                            tabItem(tab)
                                .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .frame(minWidth: 120, maxWidth: .infinity)
                .onChange(of: session.activeTabID) { _ in revealActiveTab(proxy) }
                // Тулбар меняет ширину ленты уже после появления вкладок: прокрутку надо посчитать заново.
                .onChange(of: session.tabs.count) { _ in revealActiveTab(proxy) }
                .background(
                    GeometryReader { geometry in
                        Color.clear.onChange(of: geometry.size.width) { _ in revealActiveTab(proxy) }
                    }
                )
                .onAppear { revealActiveTab(proxy) }
            }

            Button {
                session.createNewTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(L10n.tr("New Tab (⌘T)", "Новая вкладка (⌘T)"))

            overflowMenu
        }
    }

    /// Отматывает к началу и сдвигает ровно настолько, чтобы активная вкладка была видна.
    private func revealActiveTab(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let first = session.tabs.first?.id, let active = session.activeTabID else { return }
            proxy.scrollTo(first, anchor: .leading)
            proxy.scrollTo(active)
        }
    }

    /// Список всех вкладок: нужен, когда лента не вмещает названия.
    private var overflowMenu: some View {
        Menu {
            ForEach(Array(session.tabs.enumerated()), id: \.element.id) { index, tab in
                Button {
                    session.activeTabID = tab.id
                } label: {
                    if tab.id == session.activeTabID {
                        Label(tab.title, systemImage: "checkmark")
                    } else {
                        Text(tab.title)
                    }
                }
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(width: 18, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.tr("All Tabs", "Все вкладки"))
    }

    private func tabItem(_ tab: TabDocument) -> some View {
        TabItemView(
            tab: tab,
            isActive: tab.id == session.activeTabID,
            isRenaming: renamingTabID == tab.id,
            draftTitle: $draftTitle,
            onSelect: {
                if renamingTabID != tab.id {
                    renamingTabID = nil
                }
                session.activeTabID = tab.id
            },
            onStartRename: {
                guard tab.fileURL == nil else { return }
                draftTitle = tab.title
                renamingTabID = tab.id
            },
            onCommitRename: {
                session.renameTab(id: tab.id, newTitle: draftTitle)
                renamingTabID = nil
            },
            onCancelRename: {
                renamingTabID = nil
            },
            onClose: {
                if renamingTabID == tab.id { renamingTabID = nil }
                session.closeTab(id: tab.id)
            }
        )
        // Перестановка мышью: вкладку берут и кладут на место другой.
        .onDrag {
            draggedTabID = tab.id
            return NSItemProvider(object: tab.id.uuidString as NSString)
        }
        .onDrop(of: [.plainText], delegate: TabReorderDelegate(target: tab.id, dragged: $draggedTabID, session: session))
    }
}

private struct TabReorderDelegate: DropDelegate {
    let target: UUID
    @Binding var dragged: UUID?
    let session: SessionManager

    func dropEntered(info: DropInfo) {
        guard let dragged else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            session.moveTab(id: dragged, before: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragged = nil
        return true
    }
}

private struct TabItemView: View {
    @ObservedObject var tab: TabDocument
    let isActive: Bool
    let isRenaming: Bool
    @Binding var draftTitle: String
    let onSelect: () -> Void
    let onStartRename: () -> Void
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false
    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRenaming {
                TextField("", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(minWidth: 60, maxWidth: 130)
                    .focused($isTextFieldFocused)
                    .onSubmit { onCommitRename() }
                    .onExitCommand { onCancelRename() }
                    .onAppear { isTextFieldFocused = true }
            } else {
                Text(tab.title)
                    .font(.system(size: 12, weight: isActive ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 140, alignment: .leading)
                    .onTapGesture(count: 2) { onStartRename() }
                    .onTapGesture(count: 1) { onSelect() }
            }

            if tab.isDirty && tab.fileURL != nil && !isHovered {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .frame(width: 14, height: 14)
            } else {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 14, height: 14)
                        .background(isHovered ? Color.primary.opacity(0.08) : .clear)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(isHovered || isActive ? 1 : 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color(nsColor: .textBackgroundColor) : (isHovered ? Color.primary.opacity(0.05) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isActive ? Color.primary.opacity(0.1) : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onSelect() }
    }
}
