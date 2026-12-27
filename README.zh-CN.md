<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="FinSvn App Icon" />
</p>

<h1 align="center">FinSvn</h1>

<p align="center">
  <a href="README.md">English</a> | <b>简体中文</b>
</p>

<p align="center">
  <a href="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml"><img src="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/ChensirJ/FinSvn/releases/latest"><img src="https://img.shields.io/github/v/release/ChensirJ/FinSvn" alt="Release" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2013%2B-blue" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/license-MITNC--1.1-green" alt="MITNC-1.1" />
</p>

**FinSvn** 是一款专为 macOS 打造的开源、轻量、原生 **Subversion (SVN)** 客户端，采用 Swift + SwiftUI + AppKit 编写。它以 **纯状态栏常驻** 形态运行（无 Dock 图标、无主界面打扰），通过 **Finder Sync Extension** 与访达深度集成，提供实时文件/文件夹状态角标与鼠标右键快捷菜单。

---

## 核心特性

- **Finder 深度集成（图标 + 右键菜单 + 工具栏）**
  - 在 Finder 中实时显示文件与文件夹的 SVN 状态角标，子目录变更自动向上冒泡至父目录。
  - 右键菜单与 Finder 工具栏直接触发 **更新 (Update)、提交 (Commit)、差异 (Diff)、日志 (Log)、添加 (Add)、还原 (Revert)、清理 (Cleanup)**。
- **纯状态栏常驻（`LSUIElement`）**
  - 安装打开后常驻顶部 macOS 状态栏，无 Dock 图标、无主界面打扰。
  - **一键授权 Finder 扩展与鼠标右键菜单**：状态栏顶部提供一键授权按钮，自动注册并启用 `FinSvnFinderSync.appex` 并刷新 Finder。
  - **按需轻量交互**：Update / Add / Revert / Cleanup 在后台静默完成并推送系统通知；Commit / Diff / Log / Checkout 按需弹出轻量面板，用完即关。
- **中英双语支持（English / 简体中文）**
  - 默认跟随 macOS 系统语言，也可在偏好设置中一键切换中文/英文（同步作用于状态栏面板与 Finder 右键菜单）。
- **零第三方依赖**：基于 Apple 原生框架与本地 `svn --xml` CLI，稳定、快速、易编译。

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

## 安装使用

### 方式一：下载拖拽式 DMG（推荐）

1. 前往 [GitHub Releases](https://github.com/ChensirJ/FinSvn/releases/latest) 下载最新的 `FinSvn-*.dmg`。
2. 打开 `.dmg`，将 **FinSvn.app** 拖入 **Applications** 文件夹。
3. 确保已安装 Subversion CLI：
   ```bash
   brew install svn
   ```
4. 启动 **FinSvn**，点击顶部状态栏图标 → 点击 **「一键授权 Finder 扩展与右键菜单」** → 添加本地 SVN 工作副本目录，即可在 Finder 中看到实时角标和右键菜单。

### 方式二：从源码构建

```bash
git clone https://github.com/ChensirJ/FinSvn.git
cd FinSvn

# 运行端到端测试
swift test

# 编译打包 FinSvn.app（内嵌 FinSvnFinderSync.appex）
./Scripts/build.sh

# 打包拖拽式 DMG 安装镜像（输出 dist/FinSvn-*.dmg）
./Scripts/build_dmg.sh

# 或编译并直接安装到 /Applications/FinSvn.app
./Scripts/build.sh --install
```

---

## License

MITNC-1.1. See [LICENSE](LICENSE) for details.
