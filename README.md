<div align="center">

<img src="docs/icon.png" width="128" alt="Reprise">

# Reprise

**一键恢复项目的工作现场**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](App/Package.swift)
[![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)](#)
[![Zotero plugin](https://img.shields.io/badge/Zotero-plugin-CC2936?logo=zotero&logoColor=white)](zotero-plugin)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/Kiki2049/reprise?style=flat&logo=github)](https://github.com/Kiki2049/reprise/stargazers)

<b>中文</b> · <a href="README.en.md">English</a>

</div>

Reprise 是一个 macOS 原生应用，用于管理研究与开发项目的工作环境。每个项目记录其所需的编辑器窗口（本地或远程 SSH 目录）、Ghostty 终端、Chrome 窗口及其标签页、Zotero 文献和一份 Markdown 备忘。「全部打开」可一次性恢复全部内容；状态指示点实时显示各项是否已处于打开状态；「全部关闭」则将其一并关闭。

> *Reprise*：音乐术语，指乐曲中对先前段落的再现。

<p align="center"><img src="docs/screenshot.png" width="900" alt="Reprise 主界面"></p>

## ✨ 功能

- **项目即一组窗口。** 每个项目由若干条目构成，条目分为五类：
  - 🧑‍💻 **编辑器**：以 VS Code 或 Cursor 打开指定目录，支持 `~/.ssh/config` 中定义的远程主机
  - 🖥 **终端**：在指定目录（本地或远程）打开一个 Ghostty 标签页，复用已运行的 Ghostty 实例
  - 🌐 **网页**：一个 Chrome 窗口及其标签页集合。标签页为独立对象，可单独编辑、排序，或移动至其他窗口
  - 📄 **文献**：Zotero 中的 PDF 附件，可在应用内按标题检索 Zotero 文献库后添加
  - 🔗 **网址**：交由系统默认应用打开
- **全部打开 / 全部关闭。** 打开网页条目时始终新建 Chrome 窗口。关闭前列出当前处于打开状态的条目供确认：网页与文献默认选中，编辑器与终端需手动选中，以免中断未保存的编辑或正在运行的命令。
- **实时状态。** 每 5 秒检测一次各条目的打开状态：Chrome 标签页通过 AppleScript 读取，编辑器通过窗口标题识别，Ghostty 通过进程树识别，Zotero 通过配套插件获取。绿色指示点表示已打开。
- **引入当前状态。** 从当前打开的 Chrome 窗口、编辑器窗口、终端和 Zotero 标签页中勾选所需内容，一次性加入项目。已有的网页条目可通过右键菜单「从 Chrome 窗口更新」与当前窗口对齐：新开的标签页默认加入，已关闭的默认移除，均可逐项调整。
- **备忘。** 每个项目对应一份 Markdown 文件，存储位置可自行指定（例如 Obsidian 库目录）。支持在应用内预览与编辑，也可直接在 Obsidian 中打开。
- **多选。** 条目与标签页均支持单击选中、⌘ 加选与 ⇧ 连选，右键菜单对整个选区生效。

## 📋 环境要求

- macOS 14 或更高版本
- 构建需要 Xcode 命令行工具（Swift 5.9 及以上）
- 按需安装：Google Chrome、VS Code / Cursor、Ghostty、Zotero 7 及以上

## 🚀 安装

```sh
git clone https://github.com/kiki2049/reprise.git
cd reprise/App
./build.sh install      # 构建、打包、安装至 /Applications 并启动
```

其他用法：`./build.sh` 仅构建至 `App/build/Reprise.app`；`./build.sh run` 构建后直接运行。

### 🔐 权限

首次运行后，需在 系统设置 → 隐私与安全性 中为 Reprise 授予两项权限：

- **辅助功能**：读取编辑器窗口标题、控制 Ghostty
- **自动化**：控制 Google Chrome 与 System Events（首次使用时由系统弹窗询问）

### ✍️ 代码签名（可选，建议配置）

默认采用 ad-hoc 签名。此时每次重新构建后签名都会改变，macOS 会将其视为新应用，上述权限需重新授予。配置自签名的代码签名证书可避免该问题：

```sh
cd App/cert
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout key.pem -out cert.pem -config ext.cnf
openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -name "Reprise Dev" -out dev.p12 -passout pass:reprise
security import dev.p12 -k ~/Library/Keychains/login.keychain-db -P reprise -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db cert.pem
```

钥匙串中存在名为 "Reprise Dev" 的签名身份时，`build.sh` 会自动使用它签名。`cert/` 目录下的密钥文件不纳入版本控制。

### 📚 Zotero 插件

Zotero 未提供查询当前已打开文献的公开接口。为此，本项目附带一个轻量插件，在 Zotero 内置的本地 HTTP 服务（端口 23119）上注册两个端点：

- `GET  /reprise/tabs`：返回当前打开的阅读器标签页
- `POST /reprise/close {"key": ...}`：关闭指定文献的标签页

安装方式：Zotero → 工具 → 插件 → 齿轮菜单 → 从文件安装，选择 `zotero-plugin/reprise-bridge.xpi`，随后重启 Zotero。未安装插件时 Reprise 仍可正常使用，但文献的打开状态只能根据 Zotero 的会话文件推断，存在延迟，且无法从 Reprise 关闭文献。

## 🗂 本地存储

所有数据均为本地纯文本文件：

```
~/Reprise/projects/<项目名>/project.toml   # 条目
<备忘目录>/<项目名>/<项目名>.md             # 备忘；备忘目录可在设置中修改，留空则存放于项目目录内
```

`project.toml` 示例如下，可直接手动编辑：

```toml
name = "Thesis Chapter 3"
icon = "graduationcap"
color = "purple"
notes = "/path/to/vault/Projects/Thesis Chapter 3/Thesis Chapter 3.md"

[[items]]
kind = "editor"
app = "cursor"
remote = "lab-gpu"          # ~/.ssh/config 中的 Host；本地目录省略此项
path = "/home/ana/thesis/ch3-experiments"
title = "ch3-experiments"

[[items]]
kind = "ghostty"
path = "~/Writing/thesis"
title = "thesis"

[[items]]
kind = "chrome-window"
title = "文献阅读"
tabs = ["https://arxiv.org/abs/1706.03762", "https://www.overleaf.com/project"]
tabTitles = ["Attention Is All You Need", "Overleaf — thesis.tex"]

[[items]]
kind = "zotero"
key = "A1B2C3D4"            # PDF 附件的 key
title = "Attention Is All You Need"
```

`examples/projects/` 目录提供了三个示例项目。执行 `open /Applications/Reprise.app --args --projects examples/projects` 可在不影响个人数据的情况下预览。

## ⌨️ 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 新建项目 | ⌘N |
| 全部打开 | ⌘↩ |
| 全部关闭… | ⌘⇧W |
| 打开所选 / 关闭所选 | ⌘O / ⌥⌘W |
| 引入当前状态 | ⌘I |
| 添加条目 | ⌘⇧N |
| 刷新状态 | ⌘R |
| 显示 / 隐藏备忘 | ⌥⌘0 |

## 🧭 仓库结构

```
App/              SwiftUI 应用（Swift Package，由 build.sh 打包为 .app）
App/icon/         应用图标及其 CoreGraphics 生成脚本
zotero-plugin/    Zotero 插件源码及打包后的 .xpi
examples/         示例项目配置
bin/reprise       早期的 Python 命令行原型，逻辑与应用一致，仅供参考
```

## 📄 许可

MIT，详见 [LICENSE](LICENSE)。

## 🙏 致谢

TOML 解析使用 [TOMLKit](https://github.com/LebJe/TOMLKit)，备忘预览使用 [marked](https://github.com/markedjs/marked)。
