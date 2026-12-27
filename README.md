<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="FinSvn App Icon" />
</p>

<h1 align="center">FinSvn</h1>

<p align="center">
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml"><img src="https://github.com/ChensirJ/FinSvn/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/ChensirJ/FinSvn/releases/latest"><img src="https://img.shields.io/github/v/release/ChensirJ/FinSvn" alt="Release" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2013%2B-blue" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/license-MITNC--1.1-green" alt="MITNC-1.1" />
</p>

**FinSvn** is an open-source, lightweight, native **Subversion (SVN)** client built specifically for macOS in Swift, SwiftUI, and AppKit. It runs unobtrusively in the **macOS Menu Bar** (no Dock icon, no cluttered main window) and integrates deeply with **Finder** via a Finder Sync Extension for real-time status badge icons and right-click context menus.

---

## Key Features

- **Deep Finder Integration (Badges + Right-Click Menu + Toolbar)**
  - Displays crisp Retina SVN status badges on files and folders directly in Finder, with automatic child-to-parent status bubbling.
  - Right-click any file or folder in Finder to run **Update, Commit, Diff, Log, Add, Revert, Cleanup**, or **Refresh Badges**.
- **Pure Menu Bar Agent (`LSUIElement`)**
  - Lives cleanly in the macOS menu bar with zero Dock clutter and zero permanent main window.
  - **One-Click Authorization**: Register and enable the Finder Sync Extension & right-click menu in one click right from the menu bar popover.
  - **Silent Background Actions**: Update, Add, Revert, and Cleanup execute silently with native macOS notifications; Commit, Diff, Log, and Checkout open lightweight on-demand panels only when needed.
- **Bilingual (English & 简体中文)**
  - Automatically follows your macOS system language, or switch manually between **English** and **简体中文** in Preferences (applies to both the Menu Bar UI and Finder context menu).
- **Zero Third-Party Dependencies**
  - Built purely on Apple native frameworks and the standard `svn --xml` CLI.

---

## Finder Status Badges

| Badge | Identifier | Meaning |
| --- | --- | --- |
| Green Checkmark ✓ | `normal` | Clean / Synced |
| Orange Exclamation ! | `modified` | Modified (bubbles up to parent folders) |
| Blue Plus + | `added` | Added to version control |
| Red Minus − | `deleted` | Deleted / Missing |
| Red Warning ⚠ | `conflicted` | Conflicted (highest priority) |
| Gray Question ? | `unversioned` | Unversioned |
| Muted Slash ⊘ | `ignored` | Ignored (hidden by default; toggle in Preferences) |
| Purple Lock 🔒 | `locked` | Locked |

---

## Architecture

```mermaid
flowchart LR
    Finder["macOS Finder"] <--> Ext["FinSvnFinderSync.appex<br/>(Sandboxed Finder Sync Extension)"]
    Ext -- "finsvn:// URL & DistributedNotification" --> App["FinSvn.app<br/>(Menu Bar Agent + On-Demand Panels)"]
    App -- "status_snapshot.json" --> Ext
    App --> Core["FinSvnCore<br/>(XML Parser + Badge Bubbling + L10n)"]
    Core --> SVN["svn CLI (--xml)"]
```

---

## Installation

### Option 1: Download DMG (Recommended)

1. Download the latest `FinSvn-*.dmg` from [GitHub Releases](https://github.com/ChensirJ/FinSvn/releases/latest).
2. Open the `.dmg` and drag **FinSvn.app** into **Applications**.
3. Make sure Subversion CLI is installed:
   ```bash
   brew install svn
   ```
4. Launch **FinSvn**, click the branch icon in your top macOS menu bar, click **One-Click Authorize Finder & Context Menu**, and add your local SVN working copy folders.

### Option 2: Build from Source

```bash
git clone https://github.com/ChensirJ/FinSvn.git
cd FinSvn

# Run end-to-end tests against a temporary local SVN repository
swift test

# Build & sign FinSvn.app (with embedded FinSvnFinderSync.appex)
./Scripts/build.sh

# Package drag-and-drop DMG installer (dist/FinSvn-*.dmg)
./Scripts/build_dmg.sh

# Or build and install directly to /Applications/FinSvn.app
./Scripts/build.sh --install
```

---

## Project Structure

```text
FinSvn/
├── Package.swift
├── Sources/
│   ├── FinSvnCore/          # SVN CLI wrapper, XML parsers, badge bubbling, shared store, L10n, vector badges
│   ├── FinSvnApp/           # Menu bar agent (LSUIElement), one-click Finder auth, on-demand Commit/Diff/Log panels
│   └── FinSvnFinderSync/    # Finder Sync Extension (Retina badges, right-click menu, Finder toolbar button)
├── Tests/
│   └── FinSvnCoreTests/     # End-to-end integration tests with temporary local svnadmin repo
├── Resources/               # AppIcon.png, Info.plist, and Entitlements
└── Scripts/
    ├── generate_icon.swift  # Generates AppIcon.icns from Resources/AppIcon.png
    ├── make_dmg_background.swift
    ├── build.sh             # Compiles, embeds .appex, and signs FinSvn.app
    └── build_dmg.sh         # Packages drag-and-drop macOS DMG installer
```

---

## License

MITNC-1.1. See [LICENSE](LICENSE) for details.

MITNC-1.1 applies only to original project material that the project copyright holder has authority to relicense. Third-party material, dependencies, and assets remain subject to their respective licenses. See [LICENSE](LICENSE).
