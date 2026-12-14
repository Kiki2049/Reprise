<div align="center">

<img src="docs/icon.png" width="128" alt="Reprise">

# Reprise

**Restore a project's working environment in one click**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](App/Package.swift)
[![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)](#)
[![Zotero plugin](https://img.shields.io/badge/Zotero-plugin-CC2936?logo=zotero&logoColor=white)](zotero-plugin)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/Kiki2049/reprise?style=flat&logo=github)](https://github.com/Kiki2049/reprise/stargazers)

<a href="README.md">中文</a> · <b>English</b>

</div>

Reprise is a native macOS application for managing the working environment of research and development projects. Each project records the editor windows (local folders or remote SSH directories), Ghostty terminals, Chrome windows with their tabs, Zotero papers and a Markdown memo that belong to it. "Open all" restores everything at once; status indicators show in real time which items are currently open; "Close all" closes them again.

> *Reprise*: in music, the repetition of an earlier passage.

<p align="center"><img src="docs/screenshot.png" width="900" alt="Reprise main window"></p>

## ✨ Features

- **A project is a set of windows.** Each project consists of items of five kinds:
  - 🧑‍💻 **Editor**: a folder opened in VS Code or Cursor, locally or on any host defined in `~/.ssh/config`
  - 🖥 **Terminal**: a Ghostty tab in a given folder, local or remote, reusing the running Ghostty instance
  - 🌐 **Web**: a Chrome window and its set of tabs. Tabs are independent objects that can be edited, reordered and moved between windows
  - 📄 **Paper**: a PDF attachment in Zotero, added by searching the Zotero library by title from within the app
  - 🔗 **URL**: opened by the system's default application
- **Open all / Close all.** Opening a web item always creates a new Chrome window. Before closing, the items currently open are listed for confirmation: web pages and papers are selected by default, editors and terminals must be selected explicitly so that unsaved edits and running commands are not interrupted.
- **Live status.** Every 5 seconds the open state of each item is checked: Chrome tabs via AppleScript, editor windows via their titles, Ghostty via the process tree, Zotero via the bundled plugin. A green indicator means the item is open.
- **Import the current state.** Select from the Chrome windows, editor windows, terminals and Zotero tabs that are currently open and add them to a project in one step. An existing web item can be realigned with a live window via “Update from Chrome window” in its context menu: newly opened tabs are added and closed ones removed by default, each adjustable.
- **Memo.** One Markdown file per project, stored in a location of your choice (for example an Obsidian vault). It can be previewed and edited in the app or opened directly in Obsidian.
- **Multi-selection.** Items and tabs support click, ⌘-click and ⇧-click selection; the context menu applies to the whole selection.

## 📋 Requirements

- macOS 14 or later
- Xcode command line tools (Swift 5.9 or later) to build
- As needed: Google Chrome, VS Code / Cursor, Ghostty, Zotero 7 or later

## 🚀 Installation

```sh
git clone https://github.com/kiki2049/reprise.git
cd reprise/App
./build.sh install      # build, bundle, install to /Applications and launch
```

Other modes: `./build.sh` only builds `App/build/Reprise.app`; `./build.sh run` builds and launches from there.

### 🔐 Permissions

After the first launch, grant Reprise two permissions under System Settings → Privacy & Security:

- **Accessibility**: to read editor window titles and control Ghostty
- **Automation**: to control Google Chrome and System Events (the system prompts on first use)

### ✍️ Code signing (optional, recommended)

The default is an ad-hoc signature. It changes with every build, macOS then treats the app as new, and the permissions above must be granted again. A self-signed code-signing certificate avoids this:

```sh
cd App/cert
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout key.pem -out cert.pem -config ext.cnf
openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -name "Reprise Dev" -out dev.p12 -passout pass:reprise
security import dev.p12 -k ~/Library/Keychains/login.keychain-db -P reprise -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k ~/Library/Keychains/login.keychain-db cert.pem
```

When an identity named "Reprise Dev" exists in the keychain, `build.sh` signs with it automatically. Key material under `cert/` is excluded from version control.

### 📚 Zotero plugin

Zotero exposes no public interface for querying which papers are open. The repository therefore includes a small plugin that registers two endpoints on Zotero's built-in local HTTP server (port 23119):

- `GET  /reprise/tabs`: returns the reader tabs currently open
- `POST /reprise/close {"key": ...}`: closes the tab of the given paper

To install: Zotero → Tools → Plugins → gear menu → Install Plugin From File, select `zotero-plugin/reprise-bridge.xpi`, then restart Zotero. Reprise works without the plugin, but paper status is then inferred from Zotero's session file, which lags behind, and papers cannot be closed from Reprise.

## 🗂 Local storage

All data is stored as local plain-text files:

```
~/Reprise/projects/<name>/project.toml   # items
<memo folder>/<name>/<name>.md           # memo; the folder is set in Settings and defaults to the project folder
```

A `project.toml` looks as follows and can be edited by hand:

```toml
name = "Thesis Chapter 3"
icon = "graduationcap"
color = "purple"
notes = "/path/to/vault/Projects/Thesis Chapter 3/Thesis Chapter 3.md"

[[items]]
kind = "editor"
app = "cursor"
remote = "lab-gpu"          # a Host from ~/.ssh/config; omit for local folders
path = "/home/ana/thesis/ch3-experiments"
title = "ch3-experiments"

[[items]]
kind = "ghostty"
path = "~/Writing/thesis"
title = "thesis"

[[items]]
kind = "chrome-window"
title = "Related work"
tabs = ["https://arxiv.org/abs/1706.03762", "https://www.overleaf.com/project"]
tabTitles = ["Attention Is All You Need", "Overleaf — thesis.tex"]

[[items]]
kind = "zotero"
key = "A1B2C3D4"            # key of the PDF attachment
title = "Attention Is All You Need"
```

Three example projects are provided in `examples/projects/`. Run `open /Applications/Reprise.app --args --projects examples/projects` to preview them without touching personal data.

## ⌨️ Shortcuts

| Action | Keys |
| --- | --- |
| New project | ⌘N |
| Open all | ⌘↩ |
| Close all… | ⌘⇧W |
| Open selected / Close selected | ⌘O / ⌥⌘W |
| Import current state | ⌘I |
| Add item | ⌘⇧N |
| Refresh status | ⌘R |
| Show / hide memo | ⌥⌘0 |

## 🧭 Repository layout

```
App/              SwiftUI application (Swift Package, bundled into a .app by build.sh)
App/icon/         application icon and its CoreGraphics generator
zotero-plugin/    Zotero plugin source and the packaged .xpi
examples/         example project configurations
bin/reprise       early Python command-line prototype with the same logic, kept for reference
```

## 📄 License

MIT, see [LICENSE](LICENSE).

## 🙏 Acknowledgements

TOML parsing by [TOMLKit](https://github.com/LebJe/TOMLKit); memo preview by [marked](https://github.com/markedjs/marked).
