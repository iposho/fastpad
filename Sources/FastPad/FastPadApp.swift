import SwiftUI
import AppKit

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
        win.setContentSize(NSSize(width: 460, height: 470))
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
        }
    }

    func applicationWillResignActive(_ notification: Notification) {
        Task { @MainActor in
            SessionManager.shared.saveAllImmediately()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Синхронное сохранение всех буферов и манифеста перед выходом
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                SessionManager.shared.saveAllImmediately()
            }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    SessionManager.shared.saveAllImmediately()
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Никогда не спрашивать «Сохранить изменения?»
        return .terminateNow
    }
}

@main
struct FastPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = SessionManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .preferredColorScheme(session.theme.colorScheme)
                .frame(minWidth: 680, minHeight: 420)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .commands {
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
