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
                        Button(L10n.tr("Reopen as \(choice.name)", "Переоткрыть как \(choice.name)")) {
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

            Menu {
                ForEach(LineEnding.allCases) { ending in
                    Button {
                        session.setLineEnding(ending, for: tab)
                    } label: {
                        if ending == tab.lineEnding {
                            Label(ending.displayName, systemImage: "checkmark")
                        } else {
                            Text(ending.displayName)
                        }
                    }
                }
            } label: {
                Text(tab.lineEnding.displayName)
                    .font(.system(size: 11, design: .monospaced))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.tr("Line endings", "Концы строк"))

            validationBadge

            saveStatusBadge

            if let error = session.persistenceError {
                Label(L10n.tr("Session is not being saved", "Сессия не сохраняется"), systemImage: "exclamationmark.octagon.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.red)
                    .help(error)
            }

            Spacer()

            Text(L10n.tr("Ln \(pos.line), Col \(pos.column)", "Стр \(pos.line), Кол \(pos.column)"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)

            Text(countsText)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)

            Menu {
                Toggle(L10n.tr("Spaces instead of Tab", "Пробелы вместо Tab"), isOn: tab.format == .yaml ? .constant(true) : $session.useSpacesForTab)
                    .disabled(tab.format == .yaml)
                Divider()
                ForEach([2, 4, 8], id: \.self) { width in
                    Button {
                        session.tabWidth = width
                    } label: {
                        if session.tabWidth == width {
                            Label(spacesText(width), systemImage: "checkmark")
                        } else {
                            Text(spacesText(width))
                        }
                    }
                }
            } label: {
                Text(tab.format == .yaml || session.useSpacesForTab ? L10n.tr("Spaces: \(session.tabWidth)", "Пробелы: \(session.tabWidth)") : L10n.tr("Tab: \(session.tabWidth)", "Табуляция: \(session.tabWidth)"))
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

    private var countsText: String {
        let lines = tab.lineCount, chars = tab.characterCount
        if L10n.isRussian {
            return "\(lines) \(L10n.plural(lines, "строка", "строки", "строк")) · \(chars) \(L10n.plural(chars, "символ", "символа", "символов"))"
        }
        return "\(lines) \(lines == 1 ? "line" : "lines") · \(chars) \(chars == 1 ? "char" : "chars")"
    }

    private func spacesText(_ width: Int) -> String {
        L10n.tr("\(width) spaces", "\(width) \(L10n.plural(width, "пробел", "пробела", "пробелов"))")
    }

    private static let saveTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    @ViewBuilder
    private var saveStatusBadge: some View {
        switch tab.saveStatus {
        case .none:
            EmptyView()

        case .saving:
            if session.showSaveStatus {
                Text(L10n.tr("Saving…", "Сохраняется…"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary)
            }

        case .saved(let date):
            if session.showSaveStatus {
                let time = Self.saveTimeFormatter.string(from: date)
                Text(L10n.tr("Saved at \(time)", "Сохранено в \(time)"))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }

        case .failed(let reason):
            Text(L10n.tr("Not saved — \(reason)", "Не сохранилось — \(reason)"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.red)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(reason)
        }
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
                    Text(line.map { L10n.tr("Line \($0): \(message)", "Строка \($0): \(message)") } ?? message)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.red)
                }
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showErrorPopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(line.map { L10n.tr("Syntax error on line \($0)", "Синтаксическая ошибка в строке \($0)") } ?? L10n.tr("Syntax error", "Синтаксическая ошибка"))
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
