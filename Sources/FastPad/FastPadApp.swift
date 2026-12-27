import SwiftUI
import AppKit

@MainActor
final class StatusBarController: NSObject {
    static let shared = StatusBarController()
    private var statusItem: NSStatusItem?

    func update(visible: Bool) {
        if visible {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                button.image = Self.makeTemplateIcon()
                button.toolTip = "FastPad"
                button.target = self
                button.action = #selector(handleClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            statusItem = item
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            showMainWindow()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(from: sender)
        } else {
            showMainWindow()
        }
    }

    @objc func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        MainWindow.open?()
    }

    @objc private func newTabAction() {
        SessionManager.shared.createNewTab()
        showMainWindow()
    }

    @objc private func aboutAction() {
        AboutPanel.show()
    }

    @objc private func openSettingsAction() {
        SettingsWindowController.shared.show()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let showItem = NSMenuItem(title: L10n.tr("Show FastPad", "Показать FastPad"), action: #selector(showMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let newTabItem = NSMenuItem(title: L10n.tr("New Tab", "Новая вкладка"), action: #selector(newTabAction), keyEquivalent: "t")
        newTabItem.target = self
        menu.addItem(newTabItem)

        let aboutItem = NSMenuItem(title: L10n.tr("About FastPad", "О программе FastPad"), action: #selector(aboutAction), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let settingsItem = NSMenuItem(title: L10n.tr("Settings…", "Настройки…"), action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.tr("Quit FastPad", "Выйти из FastPad"), action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    private static func makeTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            // Geometric F matching the De Stijl app icon
            NSBezierPath(rect: NSRect(x: 4, y: 2.5, width: 3, height: 10.2)).fill()  // vertical stem
            NSBezierPath(rect: NSRect(x: 4, y: 12.7, width: 10.5, height: 2.8)).fill() // top beam
            NSBezierPath(rect: NSRect(x: 7, y: 8.1, width: 5.8, height: 2.6)).fill()  // middle bar
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Стандартная панель «О программе»: значок, версию и копирайт система берёт из бандла.
@MainActor
enum AboutPanel {
    static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let credits = NSMutableAttributedString(
            string: L10n.tr("A small text editor that never loses anything.\n\nPolyForm Noncommercial 1.0.0 license:\nfree for noncommercial use.\n\n", "Маленький текстовый редактор, который ничего не теряет.\n\nЛицензия PolyForm Noncommercial 1.0.0:\nбесплатно для некоммерческого использования.\n\n"),
            attributes: attributes
        )
        var link = attributes
        link[.link] = URL(string: "https://github.com/iposho/fastpad")!
        credits.append(NSAttributedString(string: "github.com/iposho/fastpad", attributes: link))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

/// SwiftUI умеет заново открыть закрытое окно только через openWindow из своей иерархии.
@MainActor
enum MainWindow {
    static let id = "main"
    static var open: (() -> Void)?
}

@MainActor
final class HelpWindowController {
    static let shared = HelpWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let win = NSWindow(contentViewController: NSHostingController(rootView: HelpView()))
            win.title = HelpLanguage.preferred.windowTitle
            win.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            win.setContentSize(NSSize(width: 620, height: 640))
            win.isReleasedWhenClosed = false
            win.center()
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    @MainActor
    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(
            rootView: SettingsView().environmentObject(SessionManager.shared)
        )
        let win = NSWindow(contentViewController: hosting)
        win.title = L10n.tr("FastPad Settings", "Настройки FastPad")
        win.styleMask = [.titled, .closable]
        win.setContentSize(NSSize(width: 580, height: 600))
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            SessionManager.shared.applyThemeAppearance()
            StatusBarController.shared.update(visible: SessionManager.shared.showInMenuBar)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return !MainActor.assumeIsolated { SessionManager.shared.showInMenuBar }
    }

    /// «Открыть с помощью», двойной клик и перетаскивание на значок в доке.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            let files = urls.filter { $0.isFileURL }
            Log.info("open from system count=\(files.count)")
            SessionManager.shared.openFiles(urls: files)
            NSApp.activate(ignoringOtherApps: true)
            if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
                MainWindow.open?()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        MainActor.assumeIsolated { MainWindow.open?() }
        return false
    }

    func applicationWillResignActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            SessionManager.shared.autoSaveAll()
            SessionManager.shared.saveAllImmediately()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            SessionManager.shared.reloadExternalChanges()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            let saved = SessionManager.shared.saveAllImmediately()
            Log.info("terminate saved=\(saved)")
            Log.flush()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // «Сохранить изменения?» не спрашиваем. Спрашиваем, только если сессию не удалось записать.
        MainActor.assumeIsolated {
            SessionManager.shared.autoSaveAll()
            if SessionManager.shared.saveAllImmediately() { return .terminateNow }
            let alert = NSAlert()
            alert.messageText = L10n.tr("Couldn’t save the session", "Не удалось сохранить сессию")
            alert.informativeText = SessionManager.shared.persistenceError ?? ""
            alert.addButton(withTitle: L10n.tr("Don’t Quit", "Не выходить"))
            alert.addButton(withTitle: L10n.tr("Quit and Lose Changes", "Выйти и потерять изменения"))
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }
}

@main
struct FastPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = SessionManager.shared

    var body: some Scene {
        Window("FastPad", id: MainWindow.id) {
            ContentView()
                .environmentObject(session)
                .frame(minWidth: 680, minHeight: 420)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L10n.tr("About FastPad", "О программе FastPad")) {
                    AboutPanel.show()
                }
            }

            CommandGroup(replacing: .help) {
                Button(HelpLanguage.preferred.windowTitle) {
                    HelpWindowController.shared.show()
                }
                .keyboardShortcut("?", modifiers: .command)
            }

            CommandGroup(replacing: .appSettings) {
                Button(L10n.tr("Settings…", "Настройки…")) {
                    SettingsWindowController.shared.show()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button(L10n.tr("New Tab", "Новая вкладка")) {
                    session.createNewTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button(L10n.tr("Open…", "Открыть…")) {
                    session.openFilePanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Menu(L10n.tr("Open Recent", "Недавние файлы")) {
                    if session.recentFiles.isEmpty {
                        Text(L10n.tr("No Recent Files", "Нет недавних файлов"))
                    } else {
                        ForEach(session.recentFiles, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                session.openFiles(urls: [url])
                            }
                        }
                        Divider()
                        Button(L10n.tr("Clear Menu", "Очистить список")) {
                            session.clearRecentFiles()
                        }
                    }
                }

                Divider()

                Button(L10n.tr("Quick Open…", "Быстрый переход…")) {
                    session.showSearchAll = false
                    session.showQuickOpen.toggle()
                }
                .keyboardShortcut("p", modifiers: .command)

                Divider()

                Button(L10n.tr("Close Tab", "Закрыть вкладку")) {
                    session.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: .command)
            }

            CommandGroup(replacing: .saveItem) {
                Button(L10n.tr("Save", "Сохранить")) {
                    session.saveActiveTab()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button(L10n.tr("Save As…", "Сохранить как…")) {
                    session.saveActiveTabAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandGroup(after: .textEditing) {
                Button(L10n.tr("Find…", "Найти…")) {
                    let item = NSMenuItem()
                    item.tag = Int(NSTextFinder.Action.showFindInterface.rawValue)
                    NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)), to: nil, from: item)
                }
                .keyboardShortcut("f", modifiers: .command)

                Button(L10n.tr("Find in All Tabs…", "Найти во всех вкладках…")) {
                    session.showQuickOpen = false
                    session.showSearchAll.toggle()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button(L10n.tr("Replace…", "Заменить…")) {
                    let item = NSMenuItem()
                    item.tag = Int(NSTextFinder.Action.showReplaceInterface.rawValue)
                    NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)), to: nil, from: item)
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

                Divider()

                Button(L10n.tr("Go to Line…", "Перейти к строке…")) {
                    NSApp.sendAction(#selector(FastPadTextView.goToLine(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("l", modifiers: .command)

                Button(L10n.tr("Select Next Occurrence", "Выбрать следующее вхождение")) {
                    NSApp.sendAction(#selector(FastPadTextView.selectNextOccurrence(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("d", modifiers: .command)
            }

            CommandGroup(after: .toolbar) {
                Button(L10n.tr("Increase Font Size", "Увеличить шрифт")) {
                    session.increaseFontSize()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button(L10n.tr("Decrease Font Size", "Уменьшить шрифт")) {
                    session.decreaseFontSize()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button(L10n.tr("Reset Font Size", "Сбросить размер шрифта")) {
                    session.resetFontSize()
                }
                .keyboardShortcut("0", modifiers: .command)

                Divider()

                Toggle(L10n.tr("Line Numbers", "Номера строк"), isOn: $session.lineNumbers)
                Toggle(L10n.tr("Word Wrap", "Перенос строк"), isOn: $session.wordWrap)
                Toggle(L10n.tr("Invisible Characters", "Невидимые символы"), isOn: $session.showInvisibles)

                Divider()

                Picker(L10n.tr("Theme", "Тема"), selection: $session.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                Divider()
            }

            CommandMenu(L10n.tr("Tabs", "Вкладки")) {
                Button(L10n.tr("Reopen Closed Tab", "Вернуть закрытую вкладку")) {
                    session.reopenClosedTab()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(session.recentlyClosed.isEmpty)

                Menu(L10n.tr("Recently Closed", "Недавно закрытые")) {
                    ForEach(session.recentlyClosed.reversed().prefix(10)) { meta in
                        Button(meta.title) { session.reopenClosedTab(id: meta.id) }
                    }
                    if !session.recentlyClosed.isEmpty {
                        Divider()
                        Button(L10n.tr("Clear Menu", "Очистить список")) { session.clearRecentlyClosed() }
                    }
                }
                .disabled(session.recentlyClosed.isEmpty)

                Divider()

                Button(L10n.tr("Next Tab", "Следующая вкладка")) {
                    session.selectAdjacentTab(1)
                }
                .keyboardShortcut(.tab, modifiers: .control)

                Button(L10n.tr("Previous Tab", "Предыдущая вкладка")) {
                    session.selectAdjacentTab(-1)
                }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])

                Divider()

                ForEach(1...9, id: \.self) { number in
                    Button(number == 9 ? L10n.tr("Last Tab", "Последняя вкладка") : L10n.tr("Tab \(number)", "Вкладка \(number)")) {
                        session.selectTab(number: number)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
                    .disabled(session.tabs.count < number && number != 9)
                }

                Divider()

                Button(L10n.tr("Compare Tabs…", "Сравнить вкладки…")) {
                    DiffWindowController.shared.show()
                }
                .disabled(session.tabs.count < 2)
            }

            CommandMenu(L10n.tr("Format", "Формат")) {
                Button(L10n.tr("Pretty Print JSON", "Форматировать JSON")) {
                    session.formatActiveJSON(minify: false)
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(session.activeTab?.format != .json)

                Button(L10n.tr("Minify JSON", "Свернуть JSON")) {
                    session.formatActiveJSON(minify: true)
                }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(session.activeTab?.format != .json)
            }
        }
    }
}
