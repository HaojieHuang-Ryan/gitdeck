<p align="center">
  <img src="app/AppIcon.png" width="128" alt="GitDeck 应用图标">
</p>

<h1 align="center">GitDeck</h1>

<p align="center">
  原生、轻量、高性能的 macOS Git 工作台，专为 Apple Silicon 打造。<br>
  AppKit 界面 · Rust 核心 · 系统 Git · 无 WebView
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

---

GitDeck 是我给自己日常开发做的 Git 客户端：在一个窗口里同时管理多个本地仓库，
一眼看清每个仓库的状态；Rebase、压缩提交、强推、删分支这类有风险的操作，
都先预览、再确认，并留好恢复入口。

<p align="center">
  <img src="docs/images/screenshot-zh-CN.png" width="100%" alt="GitDeck 窗口：顶部是三个仓库的 Repo Radar 页签，左侧是分支与 Worktree 侧栏，中间是线性提交列表（main 落后 origin/main 2 个提交），右侧是提交详情">
</p>

> **状态：** 自用工具，Demo 阶段。可以[下载最新版本](https://github.com/HaojieHuang-Ryan/gitdeck/releases/latest)，也可以从源码构建。

## 主要功能

- **Repo Radar 多仓库页签**：每张卡片展示当前分支、工作区是否干净、相对 upstream
  的领先/落后数、是否需要 Push、距上次 Fetch 多久、Worktree 数量；重开 App 恢复全部页签和顺序。
- **快速的线性提交列表**：按 `git log --date-order` 排序，不画关系图；只在本分支或只在
  upstream 上的提交分别着色；提交详情分阶段加载，先出说明再补文件统计。
- **分支 / Tag / Worktree 侧栏**：`feature/login` 这类分支自动显示为目录树，远程分支可加星标，
  本地分支和 Worktree 旁直接显示领先/落后箭头。
- **统一搜索框**：同时搜索分支、Worktree、提交和提交者。
- **常用操作都在右键菜单**：切换、新建分支或 Worktree、设置 upstream、Cherry-pick、
  Revert、撤回最新提交、压缩提交、Push、Fetch 或 Fetch + Rebase，并支持按仓库设置定时 Fetch。
- **设置**：统一字号（11–18pt，⌘+ / ⌘− 调整）、加粗显示自己的提交、修改全局或仓库级 Git 身份。
- **中英文界面**：全部界面文字均已本地化。

## 安全设计

| 规则 | 实际效果 |
| --- | --- |
| 先预览，再确认 | 谨慎和破坏性操作先展示影响；确认绑定到具体的仓库、工作树、HEAD 和目标，执行前再核对一次 |
| 永远可以回退 | 改写历史或删除前，先创建 `refs/gitdeck/undo/<时间戳>-<短 oid>` 恢复引用 |
| 隔离执行 Rebase | 在临时的 detached Worktree 里重放提交，成功且期间无并行改动才移动你的分支 |
| 不提供裸 `--force` | 只有 `--force-with-lease`；普通 Push 只允许快进 |
| 不改动你的 Git 环境 | 以参数数组调用系统 `git`，不拼接 shell 命令；hooks、SSH、签名和配置照常生效；可能含凭证的远端输出不会进入弹窗 |

## 架构

```text
┌──────────────────────────────┐
│ Swift / AppKit (thin UI)     │  薄 UI 层：窗口、菜单、Tooltip、本地化
│ NSTableView · NSOutlineView  │
└──────────────┬───────────────┘
               │ C ABI（JSON envelope）
┌──────────────▼───────────────┐
│ Rust core                    │  Rust 核心：仓库发现、读取、命令注册、
│                              │  风险等级、预览、执行、恢复引用
└──────────────┬───────────────┘
               │ 参数数组
┌──────────────▼───────────────┐
│ system git                   │  系统 Git：沿用你的 hooks、SSH、签名、配置
└──────────────────────────────┘
```

无数据库、无全量历史索引、无 WebView，也不另写一套 Git 实现。

## 安装

1. 在 [Releases](https://github.com/HaojieHuang-Ryan/gitdeck/releases/latest) 下载
   `GitDeck-<版本>-macOS-arm64.zip`，解压后把 `GitDeck.app` 拖进“应用程序”文件夹。
2. 安装包使用 ad-hoc 签名，没有经过 Apple 公证，所以第一次打开会被 macOS 拦下。
   先尝试打开一次，再到 **系统设置 → 隐私与安全性** 点 **仍要打开**；或者在终端执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/GitDeck.app
   ```

需要 Apple Silicon Mac、macOS 14 或更高版本。

## 从源码构建

需要：Apple Silicon Mac、macOS 14+、Swift 6（Xcode Command Line Tools）、Rust stable。

```bash
git clone https://github.com/HaojieHuang-Ryan/gitdeck.git
cd gitdeck
./scripts/gitdeck-dev build release     # 生成 dist/GitDeck-<worktree 名>.app
./scripts/gitdeck-dev demo /path/to/repo # 增量 debug 构建并打开指定仓库
```

`./scripts/gitdeck-dev help` 可查看全部命令。未配置证书时使用 ad-hoc 签名。
稳定的本机签名、`~/Applications` 常驻滚动版、性能诊断和完整功能说明见
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)。

### 发布

`./scripts/gitdeck-dev package` 从已提交的 HEAD 构建下载包：
`dist/GitDeck-<版本>-macOS-arm64.zip` 和对应的 `.sha256`。版本号取自 `app/Info.plist`
的 `CFBundleShortVersionString`。推送对应的 `v<版本>` tag 后，
[发布 workflow](.github/workflows/release.yml) 会在 macOS runner 上打包并发布 GitHub Release。

## 当前限制

- 首次最多加载 500 条提交，尚未实现分页。
- 撤回提交和压缩提交只能从当前 HEAD 开始，不支持交互式 Rebase。
- Fetch/Push 禁用了终端密码提示，暂无原生 AskPass 窗口。
- 提交详情只显示元信息和文件增删统计，尚未加载完整 Diff。

## 许可证

[MIT](LICENSE)
