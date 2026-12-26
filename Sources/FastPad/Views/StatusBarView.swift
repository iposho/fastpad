import SwiftUI

struct StatusBarView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tab: TabDocument
    @State private var showErrorPopover = false

    var body: some View {
        let pos = tab.cursorLineAndColumn

        HStack(spacing: 16) {
            Menu {
                ForEach(DocumentFormat.allCases) { format in
                    Button {
                        session.setFormat(format, for: tab)
                    } label: {
                        if format == tab.format {
                            Label(format.displayName, systemImage: "checkmark")
                        } else {
                            Text(format.displayName)
                        }
                    }
                }
            } label: {
                Text(tab.format.displayName)
                    .font(.system(size: 11, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if tab.fileURL != nil {
                Menu {
                    ForEach(TextEncodingInfo.choices, id: \.name) { choice in
                        Button("Переоткрыть как \(choice.name)") {
                            session.reopen(tab, as: choice.encoding)
                        }
                    }
                } label: {
                    Text(tab.encoding.displayName)
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(tab.isDirty)
            }

            validationBadge

            if let error = session.persistenceError {
                Label("Сессия не сохраняется", systemImage: "exclamationmark.octagon.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.red)
                    .help(error)
            }

            Spacer()

            Text("Ln \(pos.line), Col \(pos.column)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)

            Text("\(tab.lineCount) \(tab.lineCount == 1 ? "line" : "lines") · \(tab.characterCount) \(tab.characterCount == 1 ? "char" : "chars")")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)

            Menu {
                Toggle("Пробелы вместо Tab", isOn: $session.useSpacesForTab)
                Divider()
                ForEach([2, 4, 8], id: \.self) { width in
                    Button {
                        session.tabWidth = width
                    } label: {
                        if session.tabWidth == width {
                            Label("\(width) пробела", systemImage: "checkmark")
                        } else {
                            Text("\(width) пробела")
                        }
                    }
                }
            } label: {
                Text(session.useSpacesForTab ? "Spaces: \(session.tabWidth)" : "Tab: \(session.tabWidth)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Text("\(Int(session.fontSize)) pt")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(Divider(), alignment: .top)
    }

    @ViewBuilder
    private var validationBadge: some View {
        switch tab.validationStatus {
        case .none:
            EmptyView()

        case .valid(let text):
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text(text)
                    .foregroundColor(.secondary)
            }
            .font(.system(size: 11))

        case .invalid(let message, let line):
            Button {
                showErrorPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text(line.map { "Line \($0): \(message)" } ?? message)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.red)
                }
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showErrorPopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(line.map { "Syntax Error on Line \($0)" } ?? "Syntax Error")
                        .font(.headline)
                        .foregroundColor(.red)
                    Text(message)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: 340, alignment: .leading)
                }
                .padding(12)
            }
        }
    }
}
