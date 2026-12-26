import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject private var session: SessionManager

    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private let tabWidthOptions = [2, 4, 8]
    private let lineHeightOptions: [CGFloat] = [1.0, 1.15, 1.2, 1.35, 1.5, 1.8]

    var body: some View {
        TabView {
            page {
            Section("Сохранение") {
                Picker("Автосохранение в файл", selection: $session.autoSaveMode) {
                    ForEach(AutoSaveMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Text("Черновики и несохранённые правки переживают выход и перезагрузку всегда. Эта настройка дополнительно записывает изменения в сами открытые файлы.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Запуск") {
                Toggle("Открывать при входе в систему", isOn: Binding(
                    get: { opensAtLogin },
                    set: { setOpensAtLogin($0) }
                ))
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }

            Section("Верхняя панель (меню-бар)") {
                Toggle("Показывать иконку в верхней панели", isOn: $session.showInMenuBar)
                Text("При закрытии окна FastPad останется доступным в меню-баре.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Отладка") {
                Button("Показать логи в Finder") {
                    Log.flush()
                    NSWorkspace.shared.activateFileViewerSelecting([Log.current])
                }
                Text("Без текста, названий и путей файлов. Не больше 1,5 МБ.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            }
            .tabItem { Label("Основные", systemImage: "gearshape") }

            page {
            Section("Тема оформления") {
                Picker("Тема", selection: $session.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Label(theme.displayName, systemImage: theme.iconName)
                            .tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Шрифт и размер") {
                LabeledContent("Шрифт") {
                    FontPicker(selection: $session.fontName)
                }

                HStack(spacing: 12) {
                    Text("Размер")
                    Slider(value: $session.fontSize, in: 10...32, step: 1)
                    Text("\(Int(session.fontSize)) pt")
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 44, alignment: .trailing)
                    Button("Сброс") {
                        session.resetFontSize()
                    }
                    .controlSize(.small)
                }

                Picker("Межстрочный интервал", selection: $session.lineHeightMultiple) {
                    ForEach(lineHeightOptions, id: \.self) { height in
                        Text(String(format: "%.2g×", height)).tag(height)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Предпросмотр")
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
            .tabItem { Label("Внешний вид", systemImage: "textformat") }

            page {
            Section("Табуляция") {
                Picker("При нажатии Tab", selection: $session.useSpacesForTab) {
                    Text("Пробелы").tag(true)
                    Text("Табуляция (\\t)").tag(false)
                }
                .pickerStyle(.segmented)

                Picker("Ширина отступа", selection: $session.tabWidth) {
                    ForEach(tabWidthOptions, id: \.self) { width in
                        Text("\(width) пробела").tag(width)
                    }
                }
                .pickerStyle(.segmented)
            }
            }
            .tabItem { Label("Редактор", systemImage: "square.and.pencil") }
        }
        .padding(.top, 10)
        .frame(width: 480, height: 540)
        .preferredColorScheme(session.theme.colorScheme)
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
                TextField("Поиск шрифта", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let first = matches.first { choose(first) }
                    }
                    .padding(8)

                if matches.isEmpty {
                    Text("Ничего не найдено")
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
