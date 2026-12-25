import AppKit
import FinSvnCore
import SwiftUI

struct CheckoutSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var repoURL = ""
    @State private var destination = ""
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("从 SVN 仓库检出 (Checkout)")
                .font(.title3.bold())

            Form {
                TextField("仓库 URL（如 https://svn.example.com/trunk）", text: $repoURL)
                HStack {
                    TextField("本地保存路径", text: $destination)
                    Button("选择...") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            let repoName = URL(string: repoURL)?.lastPathComponent ?? "working-copy"
                            destination = url.appendingPathComponent(repoName.isEmpty ? "working-copy" : repoName).path
                        }
                    }
                }
                TextField("用户名（可选）", text: $username)
                SecureField("密码（可选）", text: $password)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("开始检出") {
                    Task {
                        let ok = await appState.checkout(
                            url: repoURL,
                            destination: destination,
                            username: username,
                            password: password
                        )
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(repoURL.trimmingCharacters(in: .whitespaces).isEmpty || destination.trimmingCharacters(in: .whitespaces).isEmpty || appState.isBusy)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Form {
            Section("SVN 命令行") {
                HStack {
                    TextField("svn 可执行文件路径", text: $appState.settings.svnBinaryPath)
                    Button("自动检测") {
                        if let detected = SVNClient.detectSVNBinary() {
                            appState.settings.svnBinaryPath = detected
                            appState.saveSettings()
                        }
                    }
                }
                LabeledContent("当前检测版本", value: appState.svnVersion)
            }

            Section("Finder 图标与同步") {
                Stepper(
                    "后台自动刷新间隔：\(appState.settings.autoRefreshSeconds) 秒",
                    value: $appState.settings.autoRefreshSeconds,
                    in: 2...60
                )
                Toggle("为未版本控制的文件显示灰色问号图标", isOn: $appState.settings.showUnversionedBadges)
                Toggle("为已忽略的文件显示忽略图标", isOn: $appState.settings.showIgnoredBadges)

                HStack {
                    Text(appState.finderExtensionEnabled ? "Finder 扩展状态：已启用" : "Finder 扩展状态：未启用")
                    Spacer()
                    Button("启用 / 检查扩展") {
                        appState.enableFinderExtension()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .frame(width: 480, height: 320)
        .onChange(of: appState.settings) { _ in
            appState.saveSettings()
        }
    }
}
