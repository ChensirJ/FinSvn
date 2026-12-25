import AppKit
import FinSvnCore
import SwiftUI

final class FinSvnAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Pure menu bar agent: never show a Dock icon or empty main window.
        NSApp.setActivationPolicy(.accessory)
        _ = AppState.shared
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                AppState.shared.handleDeepLink(url)
            }
        }
    }
}

@main
struct FinSvnApp: App {
    @NSApplicationDelegateAdaptor(FinSvnAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(appState)
        } label: {
            Image(systemName: "arrow.triangle.branch")
        }
        .menuBarExtraStyle(.window)
    }
}
