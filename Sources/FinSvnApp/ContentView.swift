import AppKit
import FinSvnCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            if let repo = appState.selectedRepo {
                RepositoryDetailView(repo: repo)
            } else {
                EmptyWorkspaceView()
            }
        }
        .sheet(isPresented: $appState.showCheckoutSheet) {
            CheckoutSheet()
                .environmentObject(appState)
        }
        .alert("操作提示", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("确定", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        .overlay(alignment: .bottom) {
            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(.black.opacity(0.82), in: Capsule())
                    .shadow(radius: 8)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.toastMessage)
    }
}

// MARK: - Sidebar

private struct SidebarView: View {
    @EnvironmentObject var appState: AppState
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $appState.selectedRepoID) {
                Section("工作副本") {
                    ForEach(appState.repositories) { repo in
                        HStack(spacing: 8) {
                            let count = appState.repoChangeCounts[repo.path] ?? 0
                            Image(nsImage: BadgeIcons.image(forStatus: count > 0 ? .modified : .normal, size: 16))
                                .resizable()
                                .frame(width: 16, height: 16)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(repo.path)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }

                            Spacer()

                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange, in: Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(repo.id)
                        .contextMenu {
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
                            }
                            Button("更新 (Update)") {
                                appState.selectedRepoID = repo.id
                                Task { await appState.updateSelectedRepo() }
                            }
                            Divider()
                            Button("移除监听", role: .destructive) {
                                appState.removeRepository(repo)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .onChange(of: appState.selectedRepoID) { _ in
                Task { await appState.refreshSelectedRepo() }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                for provider in providers {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        guard let data = item as? Data,
                              let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                        Task { @MainActor in
                            await appState.addRepository(at: url.path)
                        }
                    }
                }
                return true
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .padding(6)
                }
            }

            Divider()

            // Finder Sync Extension Status Footer
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(appState.finderExtensionEnabled ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(appState.finderExtensionEnabled ? "Finder 图标扩展已启用" : "Finder 图标扩展未启用")
                        .font(.caption.weight(.medium))
                    Spacer()
                }
                if !appState.finderExtensionEnabled {
                    Button("一键启用 Finder 扩展") {
                        appState.enableFinderExtension()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .background(.regularMaterial)
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    appState.pickAndAddRepository()
                } label: {
                    Label("添加目录", systemImage: "folder.badge.plus")
                }
                .help("添加本地已有的 SVN 工作副本")

                Button {
                    appState.showCheckoutSheet = true
                } label: {
                    Label("检出", systemImage: "arrow.down.circle")
                }
                .help("从远程 SVN 仓库检出 (Checkout)")
            }
        }
    }
}

// MARK: - Detail Container

private struct RepositoryDetailView: View {
    @EnvironmentObject var appState: AppState
    let repo: WatchedRepository

    var body: some View {
        VStack(spacing: 0) {
            switch appState.activeTab {
            case .changes:
                ChangesView(repo: repo)
            case .history:
                HistoryView()
            case .info:
                InfoView(repo: repo)
            }
        }
        .navigationTitle(repo.name)
        .navigationSubtitle(appState.repoInfo.map { "r\($0.revision) · \($0.url)" } ?? repo.path)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("视图", selection: $appState.activeTab) {
                    ForEach(MainTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.systemImage).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if appState.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }

                Button {
                    Task { await appState.updateSelectedRepo() }
                } label: {
                    Label("更新", systemImage: "arrow.down.to.line")
                }
                .help("SVN Update (⌘U)")
                .disabled(appState.isBusy)

                Button {
                    Task {
                        await appState.refreshAllBadges()
                        await appState.refreshSelectedRepo()
                    }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .help("刷新状态并同步 Finder 图标 (⌘R)")
                .disabled(appState.isBusy)

                Button {
                    Task { await appState.cleanupSelectedRepo() }
                } label: {
                    Label("清理", systemImage: "sparkles")
                }
                .help("SVN Cleanup")
                .disabled(appState.isBusy)

                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
                } label: {
                    Label("在 Finder 中打开", systemImage: "folder")
                }
                .help("在 Finder 中打开工作副本")
            }
        }
    }
}

// MARK: - Changes View

private struct ChangesView: View {
    @EnvironmentObject var appState: AppState
    let repo: WatchedRepository

    var body: some View {
        VSplitView {
            HSplitView {
                // Left: File status list
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        ForEach(StatusFilter.allCases) { filter in
                            Button(filter.rawValue) {
                                appState.statusFilter = filter
                            }
                            .buttonStyle(.bordered)
                            .tint(appState.statusFilter == filter ? .accentColor : .secondary)
                            .controlSize(.small)
                        }
                        Spacer()
                        Button("全选") {
                            appState.checkedPaths = Set(appState.filteredStatusItems.map(\.absolutePath))
                        }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)

                    Divider()

                    if appState.filteredStatusItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(nsImage: BadgeIcons.image(forStatus: .normal, size: 40))
                                .resizable()
                                .frame(width: 40, height: 40)
                            Text("工作副本很干净，没有待提交的变更")
                                .font(.headline)
                            Text("所有受版本控制的文件均已同步")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(appState.filteredStatusItems, selection: $appState.selectedFilePath) { item in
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

                                Image(nsImage: BadgeIcons.image(forStatus: item.status, size: 16))
                                    .resizable()
                                    .frame(width: 16, height: 16)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: item.absolutePath).lastPathComponent)
                                        .font(.body)
                                        .lineLimit(1)
                                    Text(item.relativePath)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(item.status.displayName)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                            .tag(item.absolutePath)
                            .contextMenu {
                                if item.status == .unversioned {
                                    Button("添加到 SVN (Add)") {
                                        Task { await appState.addFiles([item.absolutePath]) }
                                    }
                                }
                                if item.status == .conflicted {
                                    Button("使用本地版本解决冲突") {
                                        Task { await appState.resolveConflict([item.absolutePath], accept: "working") }
                                    }
                                    Button("使用服务器版本解决冲突") {
                                        Task { await appState.resolveConflict([item.absolutePath], accept: "theirs-full") }
                                    }
                                }
                                if item.status != .unversioned {
                                    Button("还原更改 (Revert)", role: .destructive) {
                                        Task { await appState.revertFiles([item.absolutePath]) }
                                    }
                                }
                                Divider()
                                Button("在 Finder 中显示") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.absolutePath)])
                                }
                            }
                        }
                        .onChange(of: appState.selectedFilePath) { newPath in
                            if let p = newPath {
                                Task { await appState.loadDiff(for: p) }
                            }
                        }
                    }
                }
                .frame(minWidth: 280, idealWidth: 340)

                // Right: Diff Viewer
                DiffTextView(diff: appState.activeDiff)
                    .frame(minWidth: 340)
            }

            // Bottom: Commit Bar
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    TextEditor(text: $appState.commitMessage)
                        .font(.body)
                        .frame(minHeight: 62, maxHeight: 96)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                        .overlay(alignment: .topLeading) {
                            if appState.commitMessage.isEmpty {
                                Text("输入提交说明（Commit Message）...")
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .allowsHitTesting(false)
                            }
                        }

                    VStack(spacing: 8) {
                        Button {
                            Task { await appState.commitCheckedFiles() }
                        } label: {
                            Text("提交 (\(appState.checkedPaths.count))")
                                .frame(width: 110)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(appState.isBusy || appState.checkedPaths.isEmpty || appState.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("还原已选") {
                            let targets = Array(appState.checkedPaths)
                            Task { await appState.revertFiles(targets) }
                        }
                        .frame(width: 110)
                        .disabled(appState.isBusy || appState.checkedPaths.isEmpty)
                    }
                }
            }
            .padding(10)
            .background(.bar)
        }
    }
}

// MARK: - History View

private struct HistoryView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        HSplitView {
            List(appState.logEntries, selection: $appState.selectedLogRev) { entry in
                VStack(alignment: .leading, spacing: 4) {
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
                .padding(.vertical, 3)
                .tag(entry.revision)
            }
            .frame(minWidth: 280, idealWidth: 340)
            .onChange(of: appState.selectedLogRev) { rev in
                if let r = rev, let entry = appState.logEntries.first(where: { $0.revision == r }) {
                    Task { await appState.loadLogDiff(for: entry) }
                }
            }

            VStack(spacing: 0) {
                if let rev = appState.selectedLogRev,
                   let entry = appState.logEntries.first(where: { $0.revision == rev }) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Revision r\(entry.revision)")
                                .font(.headline.monospaced())
                            Spacer()
                            Text("\(entry.author) · \(entry.date)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.message.isEmpty ? "(无提交说明)" : entry.message)
                            .font(.body)
                        if !entry.changedPaths.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(entry.changedPaths) { p in
                                        Text("\(p.action) \(p.path)")
                                            .font(.caption.monospaced())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)

                    Divider()
                    DiffTextView(diff: appState.logDiff)
                } else {
                    Text("在左侧选择一条提交记录查看变更详情")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

// MARK: - Info View

private struct InfoView: View {
    @EnvironmentObject var appState: AppState
    let repo: WatchedRepository

    var body: some View {
        Form {
            Section("工作副本") {
                LabeledContent("本地路径", value: repo.path)
                if let info = appState.repoInfo {
                    LabeledContent("当前版本", value: "r\(info.revision)")
                    LabeledContent("仓库地址", value: info.url)
                    LabeledContent("仓库根路径", value: info.repositoryRoot)
                    LabeledContent("仓库 UUID", value: info.repositoryUUID)
                }
            }

            if let info = appState.repoInfo {
                Section("最近一次提交") {
                    LabeledContent("修订版本", value: "r\(info.lastChangedRev)")
                    LabeledContent("作者", value: info.lastChangedAuthor)
                    LabeledContent("时间", value: info.lastChangedDate)
                }
            }

            Section("Finder 图标说明") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading, spacing: 10) {
                    ForEach(BadgeIcons.allBadges, id: \.identifier) { badge in
                        HStack(spacing: 8) {
                            Image(nsImage: BadgeIcons.image(for: badge, size: 20))
                                .resizable()
                                .frame(width: 20, height: 20)
                            Text(badge.label)
                                .font(.callout)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Diff Viewer

private struct DiffTextView: View {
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
                                .frame(width: 36, alignment: .trailing)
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

// MARK: - Empty State

private struct EmptyWorkspaceView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Color.accentColor)
            Text("欢迎使用 FinSvn")
                .font(.title.bold())
            Text("轻量、好用的 macOS 原生 SVN 客户端，与 Finder 深度集成并实时显示状态图标。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 12) {
                Button {
                    appState.pickAndAddRepository()
                } label: {
                    Label("添加本地工作副本", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    appState.showCheckoutSheet = true
                } label: {
                    Label("从服务器检出", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Text("也可以直接将 SVN 文件夹拖入左侧边栏")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
