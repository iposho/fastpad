import SwiftUI
import AppKit

struct TabBarView: View {
    @EnvironmentObject private var session: SessionManager
    @State private var renamingTabID: UUID?
    @State private var draftTitle: String = ""

    var body: some View {
        HStack(spacing: 4) {
            ForEach(session.tabs) { tab in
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
            .help("New Tab (⌘T)")
        }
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
