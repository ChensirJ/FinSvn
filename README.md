<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="FinSvn App Icon" />
</p>

<h1 align="center">FinSvn</h1>

<p align="center">
  <a href="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml"><img src="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/ChensirJ/FinSvn/releases/latest"><img src="https://img.shields.io/github/v/release/ChensirJ/FinSvn" alt="Release" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2013%2B-blue" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License" />
</p>

**FinSvn** 是一款专为 macOS 打造的开源、轻量、原生 **Subversion (SVN)** 客户端，采用 Swift + SwiftUI + AppKit 编写，通过 **Finder Sync Extension** 与 macOS 访达（Finder）深度集成，支持实时状态角标图标与右键快捷操作。

> A lightweight, native macOS Subversion (SVN) client with Finder Sync Extension status badges and context menus.

---

## 核心特性

- **Finder 深度集成（图标 + 右键菜单 + 工具栏）**
  - 在 Finder 中实时显示文件与文件夹的 SVN 状态角标，子目录变更自动向上冒泡至父目录。
  - 右键菜单与 Finder 工具栏直接触发 **更新 (Update)、提交 (Commit)、差异 (Diff)、日志 (Log)、添加 (Add)、还原 (Revert)、清理 (Cleanup)**。
- **纯状态栏常驻（无 Dock 图标、无主界面打扰）**
  - 安装打开后常驻顶部 macOS 状态栏，点击即可管理已监听的 SVN 工作副本、执行更新/提交/检出或刷新角标。
  - **一键授权 Finder 扩展与鼠标右键菜单**：状态栏顶部提供一键授权按钮，自动注册并启用 `FinSvnFinderSync.appex` 并刷新 Finder，免去繁琐配置。
  - 仅在右键点击「提交 / 差异 / 日志 / 检出」时按需弹出轻量级专注面板，用完即关；「更新 / 添加 / 还原 / 清理」直接在后台静默完成并弹出系统通知。
- **零第三方依赖**：基于系统原生框架与本地 `svn` CLI XML 接口，稳定、快速、易编译。

---

## Finder 状态角标说明

| 角标状态 | 标识符 | 含义 |
| --- | --- | --- |
| 绿色对勾 ✓ | `normal` | 已同步（无本地修改） |
| 橙色感叹号 ! | `modified` | 已修改（包含子目录变更向上冒泡） |
| 蓝色加号 + | `added` | 已添加到版本控制 |
| 红色减号 − | `deleted` | 已删除 / 缺失 |
| 红色警告 ⚠ | `conflicted` | 存在冲突（最高优先级） |
| 灰色问号 ? | `unversioned` | 未受版本控制 |
| 浅灰斜杠 ⊘ | `ignored` | 已忽略（默认隐藏，可在设置中开启） |
| 紫色锁头 🔒 | `locked` | 已锁定 |

---

## 架构设计

```mermaid
flowchart LR
    Finder["macOS Finder"] <--> Ext["FinSvnFinderSync.appex<br/>(Sandboxed Finder Sync Extension)"]
    Ext -- "finsvn:// URL & DistributedNotification" --> App["FinSvn.app<br/>(SwiftUI + MenuBarExtra)"]
    App -- "status_snapshot.json" --> Ext
    App --> Core["FinSvnCore<br/>(XML Parser + Badge Bubbling)"]
    Core --> SVN["svn CLI (--xml)"]
```

- `FinSvnFinderSync.appex` 运行在轻量沙箱中，不直接阻塞 Finder 进程，仅负责渲染 Retina 矢量角标与转发右键菜单操作。
- `FinSvn.app` 负责异步执行 `svn status --xml`、计算目录状态冒泡并写入共享快照，通知 Finder 立即刷新图标。

---

## 环境要求

- macOS 13.0+（Apple Silicon / Intel）
- Xcode 或 Swift 5.10+ 工具链
- Subversion CLI：
  ```bash
  brew install svn
  ```

---

## 从源码构建与安装

```bash
git clone https://github.com/ChensirJ/FinSvn.git
cd FinSvn

# 运行单元测试（自动创建临时 SVN 仓库并验证完整工作流与角标冒泡）
swift test

# 编译打包 FinSvn.app（内嵌 FinSvnFinderSync.appex）
./Scripts/build.sh

# 打包拖拽式 DMG 安装镜像（输出 dist/FinSvn-1.0.0.dmg）
./Scripts/build_dmg.sh

# 或编译并直接安装到 /Applications/FinSvn.app 且注册 Finder 扩展
./Scripts/build.sh --install
```

> 若系统 `xcode-select` 指向 CommandLineTools，请加上 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。

### 启用 Finder 扩展

1. 打开 `/Applications/FinSvn.app`，添加你的本地 SVN 工作副本（或通过 `检出` 创建）。
2. 点击左下角 **一键启用 Finder 扩展**，或在终端执行：
   ```bash
   pluginkit -e use -i com.finsvn.app.FinderSync
   ```
3. 也可在 **系统设置 → 通用 → 登录项与扩展 → 访达扩展** 中手动勾选 **FinSvn Finder 扩展**。
4. 在 Finder 中打开已添加的 SVN 目录，即可看到文件/文件夹状态角标与右键 **FinSvn** 菜单。

---

## 目录结构

```text
FinSvn/
├── Package.swift
├── Sources/
│   ├── FinSvnCore/          # SVN CLI 封装、XML 解析、目录状态冒泡、共享存储、矢量角标绘制
│   ├── FinSvnApp/           # macOS SwiftUI 主应用、菜单栏常驻、Diff 视图、设置与检出窗口
│   └── FinSvnFinderSync/    # Finder Sync Extension（角标渲染 + 右键菜单 + 工具栏按钮）
├── Tests/
│   └── FinSvnCoreTests/     # 端到端本地 SVN 仓库集成测试
├── Resources/               # Info.plist 与 Entitlements 配置
└── Scripts/
    ├── generate_icon.swift  # 自动生成 macOS AppIcon.icns
    └── build.sh             # 一键构建、签名与安装脚本
```

---

## License

MIT License. See [LICENSE](LICENSE) for details.
