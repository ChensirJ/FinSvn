import FinSvnCore
import SwiftUI

@main
struct FinSvnApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("FinSvn") {
            ContentView()
                .environmentObject(appState)
                .frame(minWidth: 880, minHeight: 560)
                .onOpenURL { url in
                    appState.handleDeepLink(url)
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加本地工作副本...") {
                    appState.pickAndAddRepository()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("从服务器检出 (Checkout)...") {
                    appState.showCheckoutSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandMenu("SVN") {
                Button("更新 (Update)") {
                    Task { await appState.updateSelectedRepo() }
                }
                .keyboardShortcut("u", modifiers: [.command])

                Button("刷新状态与 Finder 图标") {
                    Task {
                        await appState.refreshAllBadges()
                        await appState.refreshSelectedRepo()
                    }
                }
                .keyboardShortcut("r", modifiers: [.command])

                Divider()

                Button("清理 (Cleanup)") {
                    Task { await appState.cleanupSelectedRepo() }
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
        }

        MenuBarExtra("FinSvn", systemImage: "arrow.triangle.branch") {
            Button("打开 FinSvn 主窗口") {
                NSApp.activate(ignoringOtherApps: true)
                if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                    window.makeKeyAndOrderFront(nil)
                }
            }

            Button("立即刷新全部 Finder 图标") {
                Task {
                    await appState.refreshAllBadges()
                    await appState.refreshSelectedRepo()
                }
            }

            Divider()

            if appState.repositories.isEmpty {
                Text("尚未添加工作副本")
            } else {
                ForEach(appState.repositories) { repo in
                    let count = appState.repoChangeCounts[repo.path] ?? 0
                    Button("\(repo.name)\(count > 0 ? " (\(count) 处变更)" : " (已同步)")") {
                        appState.selectedRepoID = repo.id
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
                    }
                }
            }

            Divider()

            Button("退出 FinSvn") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
