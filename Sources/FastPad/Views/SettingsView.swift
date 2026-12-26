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
        Form {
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

            Section("Отладка") {
                Button("Показать логи в Finder") {
                    Log.flush()
                    NSWorkspace.shared.activateFileViewerSelecting([Log.current])
                }
                Text("Без текста, названий и путей файлов. Не больше 1,5 МБ.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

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
                Picker("Шрифт", selection: $session.fontName) {
                    Text(EditorFont.displayName(for: "")).tag("")
                    if !EditorFont.availableMonospacedFonts.isEmpty {
                        Divider()
                        ForEach(EditorFont.availableMonospacedFonts, id: \.self) { family in
                            Text(family).tag(family)
                        }
                    }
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

            Section("Верхняя панель (меню-бар)") {
                Toggle("Показывать иконку в верхней панели", isOn: $session.showInMenuBar)
                Text("При закрытии окна FastPad останется доступным в меню-баре.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
        .preferredColorScheme(session.theme.colorScheme)
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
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
