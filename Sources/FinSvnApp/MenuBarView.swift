import AppKit
import FinSvnCore
import SwiftUI

struct MenuBarPopoverView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        // Bind to settings.language so SwiftUI re-renders immediately on language switch
        let _ = appState.settings.language

        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("FinSvn")
                        .font(.headline)
                    Text(appState.svnVersion.isEmpty ? L10n.t("SVN 状态栏助手", "SVN Menu Bar Agent") : "SVN \(appState.svnVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if appState.isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        Task { await appState.refreshAllBadges() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.t("立即刷新全部 Finder 状态图标", "Refresh all Finder status badges"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            // One-click Finder Extension & Context Menu Authorization Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(appState.finderExtensionEnabled ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(appState.finderExtensionEnabled
                         ? L10n.t("Finder 图标与右键菜单已授权", "Finder Badges & Context Menu Enabled")
                         : L10n.t("Finder 图标与右键菜单未启用", "Finder Badges & Context Menu Disabled"))
                        .font(.caption.weight(.medium))
                    Spacer()
                }

                Button {
                    appState.authorizeFinderAndContextMenu(restartFinder: true)
                } label: {
                    HStack {
                        Image(systemName: appState.finderExtensionEnabled ? "checkmark.shield.fill" : "hand.tap.fill")
                        Text(appState.finderExtensionEnabled
                             ? L10n.t("重新授权并刷新 Finder 扩展", "Re-authorize & Refresh Finder Extension")
                             : L10n.t("一键授权 Finder 扩展与右键菜单", "One-Click Authorize Finder & Context Menu"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(appState.finderExtensionEnabled ? .green : .accentColor)
                .controlSize(.small)

                if let banner = appState.statusBanner {
                    Text(banner)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.quaternary.opacity(0.45))

            Divider()

            // Watched Repositories List
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("已监听工作副本 (\(appState.repositories.count))", "Watched Working Copies (\(appState.repositories.count))"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                if appState.repositories.isEmpty {
                    VStack(spacing: 6) {
                        Text(L10n.t("尚未添加 SVN 工作副本", "No SVN Working Copies Added"))
                            .font(.callout.weight(.medium))
                        Text(L10n.t("添加本地目录后，Finder 将自动显示状态图标并启用右键 SVN 菜单", "Add a local SVN folder to show status badges and right-click actions in Finder"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 16)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(appState.repositories) { repo in
                                RepoMenuRow(repo: repo)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    }
                    .frame(maxHeight: 220)
                }
            }

            Divider()

            // Bottom Action Bar
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Button {
                        appState.pickAndAddRepository()
                    } label: {
                        Label(L10n.t("添加目录", "Add Folder"), systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        appState.openPanel(.checkout)
                    } label: {
                        Label(L10n.t("检出仓库", "Checkout"), systemImage: "arrow.down.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                HStack {
                    Button(L10n.t("偏好设置...", "Preferences...")) {
                        appState.openPanel(.settings)
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button(L10n.t("退出 FinSvn", "Quit FinSvn")) {
                        NSApp.terminate(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.85))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 348)
        .onAppear {
            appState.checkFinderExtensionStatus()
        }
    }
}

private struct RepoMenuRow: View {
    @EnvironmentObject var appState: AppState
    let repo: WatchedRepository

    var body: some View {
        let count = appState.repoChangeCounts[repo.path] ?? 0
        HStack(spacing: 8) {
            Image(nsImage: BadgeIcons.image(forStatus: count > 0 ? .modified : .normal, size: 16))
                .resizable()
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(repo.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if count > 0 {
                        Text("\(count)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange, in: Capsule())
                    }
                }
                Text(repo.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("在 Finder 中打开", "Reveal in Finder"))

                Button {
                    Task { await appState.update(paths: [repo.path]) }
                } label: {
                    Image(systemName: "arrow.down.to.line")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("更新 (Update)", "SVN Update"))

                Button {
                    appState.selectedRepoID = repo.id
                    Task {
                        await appState.loadSelectedRepoChanges()
                        appState.openPanel(.commit)
                    }
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .buttonStyle(.borderless)
                .help(L10n.t("提交 (Commit)", "SVN Commit"))

                Button {
                    appState.removeRepository(repo)
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(L10n.t("移除监听", "Stop Watching"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }
}
