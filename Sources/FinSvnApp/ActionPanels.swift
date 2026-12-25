import AppKit
import FinSvnCore
import SwiftUI

// MARK: - Lightweight Commit Panel

struct CommitPanelView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                VStack(spacing: 0) {
                    HStack {
                        Text(appState.selectedRepo?.name ?? "工作副本")
                            .font(.headline)
                        Spacer()
                        Button("全选") {
                            appState.checkedPaths = Set(appState.changedStatusItems.map(\.absolutePath))
                        }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(10)

                    Divider()

                    if appState.changedStatusItems.isEmpty {
                        VStack(spacing: 8) {
                            Image(nsImage: BadgeIcons.image(forStatus: .normal, size: 36))
                                .resizable()
                                .frame(width: 36, height: 36)
                            Text("没有待提交的变更")
                                .font(.callout.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(appState.changedStatusItems, selection: $appState.selectedFilePath) { item in
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { appState.checkedPaths.contains(item.absolutePath) },
                                    set: { isOn in
                                        if isOn {
                                            appState.checkedPaths.insert(item.absolutePath)
                                        } else {
                                            appState.checkedPaths.remove(item.absolutePath)
                                        }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()

                                Image(nsImage: BadgeIcons.image(forStatus: item.status, size: 15))
                                    .resizable()
                                    .frame(width: 15, height: 15)

                                Text(item.relativePath)
                                    .font(.callout)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.status.displayName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(item.absolutePath)
                        }
                        .onChange(of: appState.selectedFilePath) { newPath in
                            if let p = newPath {
                                Task { await appState.loadDiff(for: p) }
                            }
                        }
                    }
                }
                .frame(minWidth: 260, idealWidth: 300)

                DiffViewer(diff: appState.activeDiff)
                    .frame(minWidth: 320)
            }

            Divider()

            HStack(alignment: .top, spacing: 10) {
                TextEditor(text: $appState.commitMessage)
                    .font(.body)
                    .frame(height: 68)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                    .overlay(alignment: .topLeading) {
                        if appState.commitMessage.isEmpty {
                            Text("输入提交说明（Commit Message）...")
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }

                VStack(spacing: 8) {
                    Button {
                        Task {
                            let ok = await appState.commitCheckedFiles()
                            if ok {
                                appState.closePanel(.commit)
                            }
                        }
                    } label: {
                        Text("提交 (\(appState.checkedPaths.count))")
                            .frame(width: 100)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appState.isBusy || appState.checkedPaths.isEmpty || appState.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("关闭") {
                        appState.closePanel(.commit)
                    }
                    .frame(width: 100)
                }
            }
            .padding(10)
            .background(.bar)
        }
        .alert("操作提示", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("确定", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
    }
}

// MARK: - Lightweight Diff Panel

struct DiffPanelView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(appState.selectedFilePath ?? "文件差异")
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                Button("关闭") {
                    appState.closePanel(.diff)
                }
            }
            .padding(10)
            .background(.bar)
            Divider()
            DiffViewer(diff: appState.activeDiff)
        }
    }
}

// MARK: - Lightweight Log Panel

struct LogPanelView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        HSplitView {
            List(appState.logEntries, selection: $appState.selectedLogRev) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("r\(entry.revision)")
                            .font(.caption.monospaced().bold())
                            .foregroundStyle(Color.accentColor)
                        Text(entry.author.isEmpty ? "unknown" : entry.author)
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text(String(entry.date.prefix(10)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.message.isEmpty ? "(无提交说明)" : entry.message)
                        .font(.callout)
                        .lineLimit(2)
                }
                .padding(.vertical, 2)
                .tag(entry.revision)
            }
            .frame(minWidth: 260, idealWidth: 300)
            .onChange(of: appState.selectedLogRev) { rev in
                if let r = rev, let entry = appState.logEntries.first(where: { $0.revision == r }) {
                    Task { await appState.loadLogDiff(for: entry) }
                }
            }

            DiffViewer(diff: appState.logDiff)
        }
    }
}

// MARK: - Lightweight Checkout Panel

struct CheckoutPanelView: View {
    @EnvironmentObject var appState: AppState
    @State private var repoURL = ""
    @State private var destination = ""
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                TextField("仓库 URL", text: $repoURL)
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
                Button("取消") { appState.closePanel(.checkout) }
                Button("开始检出") {
                    Task {
                        let ok = await appState.checkout(
                            url: repoURL,
                            destination: destination,
                            username: username,
                            password: password
                        )
                        if ok { appState.closePanel(.checkout) }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(repoURL.trimmingCharacters(in: .whitespaces).isEmpty || destination.trimmingCharacters(in: .whitespaces).isEmpty || appState.isBusy)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
    }
}

// MARK: - Lightweight Settings Panel

struct SettingsPanelView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Form {
            Section("SVN 命令行") {
                HStack {
                    TextField("svn 路径", text: $appState.settings.svnBinaryPath)
                    Button("自动检测") {
                        if let detected = SVNClient.detectSVNBinary() {
                            appState.settings.svnBinaryPath = detected
                            appState.saveSettings()
                        }
                    }
                }
                LabeledContent("当前检测版本", value: appState.svnVersion)
            }

            Section("Finder 图标与右键授权") {
                Stepper(
                    "后台自动刷新间隔：\(appState.settings.autoRefreshSeconds) 秒",
                    value: $appState.settings.autoRefreshSeconds,
                    in: 2...60
                )
                Toggle("显示未版本控制（?）图标", isOn: $appState.settings.showUnversionedBadges)
                Toggle("显示已忽略（⊘）图标", isOn: $appState.settings.showIgnoredBadges)

                HStack {
                    Text(appState.finderExtensionEnabled ? "Finder 扩展状态：已启用" : "Finder 扩展状态：未启用")
                    Spacer()
                    Button("一键授权并重启 Finder") {
                        appState.authorizeFinderAndContextMenu(restartFinder: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: appState.settings) { _ in
            appState.saveSettings()
        }
    }
}

// MARK: - Shared Diff Viewer

struct DiffViewer: View {
    let diff: String

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            if diff.isEmpty {
                Text("选择文件以预览差异 (Diff)")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let lines = diff.split(separator: "\n", omittingEmptySubsequences: false)
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, rawLine in
                        let line = String(rawLine)
                        HStack(spacing: 8) {
                            Text("\(idx + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 34, alignment: .trailing)
                            Text(line.isEmpty ? " " : line)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(lineColor(for: line))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1)
                        .background(lineBackground(for: line))
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func lineColor(for line: String) -> Color {
        if line.hasPrefix("+") && !line.hasPrefix("+++") { return .green }
        if line.hasPrefix("-") && !line.hasPrefix("---") { return .red }
        if line.hasPrefix("@@") { return .cyan }
        if line.hasPrefix("Index:") || line.hasPrefix("===") { return .secondary }
        return .primary
    }

    private func lineBackground(for line: String) -> Color {
        if line.hasPrefix("+") && !line.hasPrefix("+++") { return Color.green.opacity(0.10) }
        if line.hasPrefix("-") && !line.hasPrefix("---") { return Color.red.opacity(0.10) }
        if line.hasPrefix("@@") { return Color.cyan.opacity(0.08) }
        return .clear
    }
}
