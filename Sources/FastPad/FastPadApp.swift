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
        let showItem = NSMenuItem(title: "Показать FastPad", action: #selector(showMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let newTabItem = NSMenuItem(title: "Новая вкладка", action: #selector(newTabAction), keyEquivalent: "t")
        newTabItem.target = self
        menu.addItem(newTabItem)

        let aboutItem = NSMenuItem(title: "О программе FastPad", action: #selector(aboutAction), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let settingsItem = NSMenuItem(title: "Настройки…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Выйти из FastPad", action: #selector(quitAction), keyEquivalent: "q")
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
            string: "Маленький текстовый редактор, который ничего не теряет.\n\nЛицензия PolyForm Noncommercial 1.0.0:\nбесплатно для некоммерческого использования.\n\n",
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
        win.title = "Настройки FastPad"
        win.styleMask = [.titled, .closable]
        win.setContentSize(NSSize(width: 480, height: 540))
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
            alert.messageText = "Не удалось сохранить сессию"
            alert.informativeText = SessionManager.shared.persistenceError ?? ""
            alert.addButton(withTitle: "Не выходить")
            alert.addButton(withTitle: "Выйти и потерять изменения")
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
                .preferredColorScheme(session.theme.colorScheme)
                .frame(minWidth: 680, minHeight: 420)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("О программе FastPad") {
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
                Button("Settings…") {
                    SettingsWindowController.shared.show()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("New Tab") {
                    session.createNewTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Open…") {
                    session.openFilePanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Divider()

                Button("Close Tab") {
                    session.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: .command)
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    session.saveActiveTab()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save As…") {
                    session.saveActiveTabAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandGroup(after: .textEditing) {
                Button("Find…") {
                    let item = NSMenuItem()
                    item.tag = Int(NSTextFinder.Action.showFindInterface.rawValue)
                    NSApp.sendAction(#selector(NSTextView.performFindPanelAction(_:)), to: nil, from: item)
                }
                .keyboardShortcut("f", modifiers: .command)
            }

            CommandGroup(after: .toolbar) {
                Button("Increase Font Size") {
                    session.increaseFontSize()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Decrease Font Size") {
                    session.decreaseFontSize()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Reset Font Size") {
                    session.resetFontSize()
                }
                .keyboardShortcut("0", modifiers: .command)

                Divider()

                Picker("Theme", selection: $session.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                Divider()
            }

            CommandMenu("Format") {
                Button("Pretty Print JSON") {
                    session.formatActiveJSON(minify: false)
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(session.activeTab?.format != .json)

                Button("Minify JSON") {
                    session.formatActiveJSON(minify: true)
                }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(session.activeTab?.format != .json)
            }
        }
    }
}
