<div align="center">

<img src="Assets/FocusLedger-AppIcon-v2.png" width="112" height="112" alt="FocusLedger App Icon" />

# FocusLedger（专注账本）

**完全本地、原生的 macOS 专注计时与每日工作统计应用。**

[![Release](https://img.shields.io/github/v/release/M3lch1or/FocusLedger?style=flat-square)](https://github.com/M3lch1or/FocusLedger/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/M3lch1or/FocusLedger/ci.yml?style=flat-square&label=CI)](https://github.com/M3lch1or/FocusLedger/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)

[English](README.md) · **简体中文**

</div>

---

FocusLedger（专注账本）是一款使用 SwiftUI 构建的轻量级原生 macOS 应用，坚持 **100% 本地离线运行、零遥测、无云端账号**。它将灵活的专注/休息计时器、自定义日界线统计、自然年热力图和基于色组卡的领域配色整合在一起，所有记录只保存在你的 Mac 本机。

## 核心功能

### 专注与休息计时
- **自定义领域与子项目**：不预置僵化分类，按自己的工作或学习结构自由建立领域和子项目。
- **原生菜单栏倒计时**：单色状态栏图标与实时倒计时，支持快捷暂停、继续与停止操作。
- **弹性中断记录**：暂停、继续或提前中断均会如实记录实际专注时长，不浪费已投入的时间。
- **专注完成与追加专注**：专注结束后可选择休息、追加专注或结束本轮。支持添加/删除 `1–240` 分钟的升序「＋预设」；追加专注可随时结束，保留原定达标状态并标注「＋额外完成 X 分钟」，不额外增加轮次。
- **休息时长与累计续休息**：专注前及完成后均可调整休息时长（`1–120` 分钟预设）；休息到时或提前结束后仍可继续休息，多次休息累计归入同一轮记录，时间段图保留各段实际休息区间。
- **系统通知与断点恢复**：支持系统横幅通知、完成时自动唤起主窗口、放彩带反馈；退出并重开后自动恢复未完成的计时与续休息状态。

### 统计与每日账本
- **工作时间统计**：统一统计工作时间（实际专注＋实际休息）并分别展示两项明细，兼容旧版未记录休息的数据。
- **自然年热力图**：按每日工作时间分级着色，展示年度累计工作时间；点击任意日期可联动查看当天与所在周、月统计。
- **可配置每日起算时间**：在左侧栏「设置」中选择 `00:00–23:00` 整点作为统计分界（默认 `04:00`），凌晨跨夜的专注依然归入前一天；夏令时边界按当地钟表时间统一处理。
- **日工作细则与补录**：
  - 「大类总览」与「子项细分」占比图，以绿色展示休息时间。
  - 小时时间段图按每小时 `0–60` 分钟精确绘制色块。
  - 支持通过快捷键 `⌘N` 或空状态入口补录历史专注记录。

### 色组卡与自由取色
- **自定义色组卡**：在「设置 → 色组卡」新建或编辑色卡，配置 1 个主色与 `1–12` 个辅色，内置「暖阳」「海蓝」「森林」「紫藤」四组可编辑初始色卡。
- **智能辅色生成**：基于 [Material Color Utilities](https://github.com/material-foundation/material-color-utilities) 一键生成「邻近色」「暖色调」「冷色调」辅色并支持逐个微调。
- **多方式取色**：集成 [ColorSelector](https://github.com/jaywcjlove/ColorSelector)，支持色卡选色、大面积取色面板、屏幕吸管以及 3/6 位 HEX 输入；修改或删除色卡不会影响已使用的领域及历史记录配色。

### 本地数据安全与可选 WebDAV 同步
- **纯本机优先、零遥测**：所有数据默认仅保存在 `~/Library/Application Support/FocusLedger/focus-data.json`，无需登录任何官方云账号。
- **可选 WebDAV 双向同步**：可在「设置 → WebDAV 同步」启用自定义 WebDAV（支持 HTTPS 云盘如坚果云/Nextcloud，以及内网/Tailscale HTTP NAS），安全合并同步专注记录、领域与子项目、色组卡、计时预设、每日起算时间、外观主题及图表粒度偏好；正在运行的倒计时状态与 WebDAV 密码保留在本地（`webdav-config.json` 以 `0600` 权限保存）。
- **异常读写保护**：删除领域不会删除历史专注记录；数据读取失败时自动暂停保存与同步以保护原文件；写入失败时保留待保存状态，退出前若仍无法写入会取消退出并提示检查磁盘空间与权限。

---

## 安装与更新

### 方式一：通过 Homebrew Tap 安装（推荐）

```sh
brew tap M3lch1or/tap
brew install --cask M3lch1or/tap/focusledger
```

> **说明**：
> - 若 Homebrew 7+ 提示需要先信任第三方 Tap，执行一次 `brew trust m3lch1or/tap` 后再继续安装即可。
> - 由于当前开源发布包采用本机临时签名（尚未经过 Apple Developer ID 公证，且 Homebrew 7+ 已移除 `--no-quarantine` 参数），安装后首次打开若被 macOS 拦截，执行 `xattr -cr /Applications/FocusLedger.app`（或在「系统设置 → 隐私与安全性」点击 **仍要打开**）即可。

后续接收版本更新：
```sh
brew update && brew upgrade --cask focusledger
```

> 升级仅替换 `/Applications/FocusLedger.app`，不会影响 `~/Library/Application Support/FocusLedger/` 下的本地专注记录。若升级后首次启动再次出现拦截提示，重新执行一次 `xattr -cr /Applications/FocusLedger.app` 即可。

### 方式二：下载预编译版本

1. 前往 [Releases](https://github.com/M3lch1or/FocusLedger/releases) 页面下载最新版本的 `.dmg`（或 `.zip`）。
2. 如旧版本正在运行请先退出，随后打开 `.dmg` 并把 **FocusLedger.app** 拖入 **应用程序（Applications）** 文件夹（更新时选择替换即可，本地专注记录会完整保留）。
3. **首次启动提示说明**：由于当前开源发布包采用本机临时签名（尚未经过 Apple Developer ID 公证），首次从网络下载打开时 macOS 可能会提示“无法验证开发者”或“已损坏”。可通过以下任一方式允许运行：
   - 在终端执行：
     ```sh
     xattr -cr /Applications/FocusLedger.app
     ```
   - 或打开「系统设置 → 隐私与安全性」，点击底部的 **仍要打开**。

### 方式三：从源码构建

**环境要求：**
- macOS 14 Sonoma 或更高版本
- Swift 6.0 及以上（推荐 Swift 6.1+ 或安装完整 Xcode）

使用 Swift Package Manager 直接运行：
```sh
git clone https://github.com/M3lch1or/FocusLedger.git
cd FocusLedger
swift run FocusLedger
```

构建 `.app` 应用包：
```sh
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open .build/FocusLedger.app
```

运行测试套件：
```sh
swift test
```

---

## 目录结构

```text
FocusLedger/
├── Assets/                  # 应用图标源文件
├── Packaging/               # Info.plist、.icns 图标与 ThirdPartyNotices.txt
├── Sources/
│   ├── FocusLedger/         # SwiftUI 视图、AppModel、菜单栏状态项与系统服务
│   └── FocusLedgerCore/     # 领域模型、统计引擎、色组卡逻辑与本地 JSON 存储
├── Tests/
│   ├── FocusLedgerCoreTests/
│   └── FocusLedgerTests/
├── Vendor/                  # 离线内嵌依赖（ColorSelector 与 MaterialColorUtilities）
├── scripts/
│   ├── build-app.sh         # 构建 FocusLedger.app
│   └── package-release.sh   # 构建通用二进制 .app、.dmg、.zip 与 SHA256SUMS.txt
└── Package.swift
```

---

## 第三方开源许可

为支持命令行离线构建，第三方依赖源码存放于 `Vendor/`，完整声明随应用附带于 `Contents/Resources/ThirdPartyNotices.txt` 及 [Packaging/ThirdPartyNotices.txt](Packaging/ThirdPartyNotices.txt)：
- [ColorSelector](https://github.com/jaywcjlove/ColorSelector) (`2.3.1`) — MIT License
- [Material Color Utilities](https://github.com/material-foundation/material-color-utilities)（Hct, Utils, Temperature 子集）— Apache-2.0 License

## 参与贡献与隐私安全

- 欢迎提交 Issue 或 Pull Request！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 版本变更记录见 [CHANGELOG.md](CHANGELOG.md)，隐私与漏洞反馈政策见 [SECURITY.md](SECURITY.md)。

## 开源协议

FocusLedger 基于 [MIT License](LICENSE) 开源。
