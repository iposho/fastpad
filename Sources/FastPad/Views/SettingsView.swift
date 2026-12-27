import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject private var session: SessionManager

    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private let tabWidthOptions = [2, 4, 8]
    private let lineHeightOptions: [CGFloat] = [1.0, 1.15, 1.2, 1.35, 1.5, 1.8]

    private func changeLimit(_ limit: Int) {
        guard limit >= session.recentlyClosed.count || confirmRemoval() else { return }
        session.historyLimit = limit
    }

    private func confirmRemoval() -> Bool {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Remove closed tabs from history?", "Удалить закрытые вкладки из истории?")
        alert.informativeText = L10n.tr("Removed text cannot be restored with ⇧⌘T.", "Удалённый текст нельзя будет вернуть через ⇧⌘T.")
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        alert.addButton(withTitle: L10n.tr("Remove", "Удалить"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    var body: some View {
        TabView {
            page {
            Section {
                Picker(L10n.tr("Language", "Язык интерфейса"), selection: $session.language) {
                    Text(L10n.tr("System", "Как в системе")).tag("system")
                    Text("English").tag("en")
                    Text("Русский").tag("ru")
                }
                Text(L10n.tr("Applies after restarting FastPad.", "Изменится после перезапуска FastPad.")).font(.caption)
            }

            Section(L10n.tr("Startup", "Запуск")) {
                Toggle(L10n.tr("Open at login", "Открывать при входе в систему"), isOn: Binding(
                    get: { opensAtLogin },
                    set: { setOpensAtLogin($0) }
                ))
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }

            Section(L10n.tr("Menu bar", "Верхняя панель (меню-бар)")) {
                Toggle(L10n.tr("Show icon in the menu bar", "Показывать иконку в верхней панели"), isOn: $session.showInMenuBar)
                Text(L10n.tr("FastPad stays available in the menu bar after the window is closed.", "При закрытии окна FastPad останется доступным в меню-баре."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(L10n.tr("Debug", "Отладка")) {
                Button(L10n.tr("Show Logs in Finder", "Показать логи в Finder")) {
                    Log.flush()
                    NSWorkspace.shared.activateFileViewerSelecting([Log.current])
                }
                Text(L10n.tr("No text, file names or paths. At most 1.5 MB.", "Без текста, названий и путей файлов. Не больше 1,5 МБ."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            }
            .tabItem { Label(L10n.tr("General", "Основные"), systemImage: "gearshape") }

            page {
            Section(L10n.tr("Saving", "Сохранение")) {
                Picker(L10n.tr("Auto save to file", "Автосохранение в файл"), selection: $session.autoSaveMode) {
                    ForEach(AutoSaveMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Text(L10n.tr("Drafts and unsaved edits always survive quitting and rebooting. This setting additionally writes changes into the open files themselves.", "Черновики и несохранённые правки переживают выход и перезагрузку всегда. Эта настройка дополнительно записывает изменения в сами открытые файлы."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle(L10n.tr("Show save status in status bar", "Показывать статус сохранения в строке состояния"), isOn: $session.showSaveStatus)
            }

            Section(L10n.tr("Closed tabs", "Закрытые вкладки")) {
                Picker(L10n.tr("Keep", "Хранить"), selection: Binding(
                    get: { session.historyLimit }, set: { changeLimit($0) }
                )) {
                    ForEach(SessionManager.historyLimits, id: \.self) { limit in
                        Text(limit == 0 ? L10n.tr("None", "Не хранить") : String(limit)).tag(limit)
                    }
                }
                Text(L10n.tr("History keeps text on disk even after Don’t Save. Turning it off disables ⇧⌘T.", "История хранит текст на диске даже после «Не сохранять». Без истории ⇧⌘T не работает.")).font(.caption)
                Button(L10n.tr("Clear History", "Очистить историю")) {
                    if confirmRemoval() { session.clearRecentlyClosed() }
                }.disabled(session.recentlyClosed.isEmpty)
            }
            }
            .tabItem { Label(L10n.tr("Files", "Файлы"), systemImage: "folder") }

            page {
            Section(L10n.tr("Theme", "Тема оформления")) {
                Picker(L10n.tr("Theme", "Тема"), selection: $session.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Label(theme.displayName, systemImage: theme.iconName)
                            .tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(L10n.tr("Font and size", "Шрифт и размер")) {
                LabeledContent(L10n.tr("Font", "Шрифт")) {
                    FontPicker(selection: $session.fontName)
                }

                HStack(spacing: 12) {
                    Text(L10n.tr("Size", "Размер"))
                    Slider(value: $session.fontSize, in: 10...32, step: 1)
                    Text("\(Int(session.fontSize)) pt")
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 44, alignment: .trailing)
                    Button(L10n.tr("Reset", "Сброс")) {
                        session.resetFontSize()
                    }
                    .controlSize(.small)
                }

                Picker(L10n.tr("Line height", "Межстрочный интервал"), selection: $session.lineHeightMultiple) {
                    ForEach(lineHeightOptions, id: \.self) { height in
                        Text(String(format: "%.2g×", height)).tag(height)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("Preview", "Предпросмотр"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    let indent = session.useSpacesForTab
                        ? String(repeating: " ", count: session.tabWidth)
                        : "\t"
                    Text("func hello() {\n\(indent)let msg = \"FastPad\"\n\(indent)print(msg)\n}")
                        .font(Font(EditorFont.resolve(name: session.fontName, size: session.fontSize)))
                        .lineSpacing(max(0, (session.lineHeightMultiple - 1.0) * session.fontSize))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .textBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .padding(.top, 4)
            }
            }
            .tabItem { Label(L10n.tr("Appearance", "Внешний вид"), systemImage: "textformat") }

            page {
            Section(L10n.tr("Indentation", "Табуляция")) {
                Picker(L10n.tr("On Tab key", "При нажатии Tab"), selection: $session.useSpacesForTab) {
                    Text(L10n.tr("Spaces", "Пробелы")).tag(true)
                    Text(L10n.tr("Tab (\\t)", "Табуляция (\\t)")).tag(false)
                }
                .pickerStyle(.segmented)

                Picker(L10n.tr("Indent width", "Ширина отступа"), selection: $session.tabWidth) {
                    ForEach(tabWidthOptions, id: \.self) { width in
                        Text(L10n.tr("\(width) spaces", "\(width) \(L10n.plural(width, "пробел", "пробела", "пробелов"))")).tag(width)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(L10n.tr("Editor", "Редактор")) {
                Toggle(L10n.tr("Line numbers", "Номера строк"), isOn: $session.lineNumbers)
                Toggle(L10n.tr("Word wrap", "Перенос строк"), isOn: $session.wordWrap)
                Toggle(L10n.tr("Show invisible characters", "Показывать невидимые символы"), isOn: $session.showInvisibles)
                Toggle(L10n.tr("Trim trailing whitespace on save", "Обрезать пробелы в конце строк при сохранении"), isOn: $session.trimTrailingWhitespaceOnSave)
            }
            }
            .tabItem { Label(L10n.tr("Editor", "Редактор"), systemImage: "square.and.pencil") }

            page {
                Toggle(L10n.tr("Syntax highlighting", "Подсветка синтаксиса"), isOn: $session.syntaxEnabled)
                Picker(L10n.tr("Open Markdown and CSV in", "Открывать Markdown и CSV"), selection: $session.openingMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }
            .tabItem { Label(L10n.tr("Formats", "Форматы"), systemImage: "doc.text") }
        }
        .padding(.top, 10)
        .frame(width: 580, height: 600)
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        Form(content: content)
            .formStyle(.grouped)
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Список шрифтов с поиском: в обычном выпадающем меню печатать нечего.
private struct FontPicker: View {
    @Binding var selection: String
    @State private var isOpen = false
    @State private var query = ""
    @FocusState private var isSearchFocused: Bool

    private var matches: [String] {
        let all = [""] + EditorFont.availableMonospacedFonts
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return all }
        return all.filter { EditorFont.displayName(for: $0).localizedCaseInsensitiveContains(needle) }
    }

    var body: some View {
        Button {
            query = ""
            isOpen.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(EditorFont.displayName(for: selection))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                TextField(L10n.tr("Search fonts", "Поиск шрифта"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let first = matches.first { choose(first) }
                    }
                    .padding(8)

                if matches.isEmpty {
                    Text(L10n.tr("Nothing found", "Ничего не найдено"))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(matches, id: \.self) { family in
                        Button {
                            choose(family)
                        } label: {
                            HStack {
                                Text(EditorFont.displayName(for: family))
                                    .font(Font(EditorFont.resolve(name: family, size: 13)))
                                Spacer()
                                if family == selection {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 280, height: 320)
            .onAppear { isSearchFocused = true }
        }
    }

    private func choose(_ family: String) {
        selection = family
        isOpen = false
    }
}
