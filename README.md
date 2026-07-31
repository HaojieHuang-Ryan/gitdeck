# GitDeck

原生、轻量、高性能的 macOS Git 工作台，专为 Apple Silicon Mac 打造。

## 技术路线

- AppKit 原生窗口：`NSTableView`、`NSOutlineView`、`NSMenu`
- Swift 薄 UI 层：窗口、菜单、Tooltip、本地化
- Rust 核心：仓库读取、命令注册、安全预览、Git 操作和恢复引用
- 系统 Git：兼容用户现有的 hooks、SSH、签名和配置
- 无 WebView、无提交关系图、无数据库、无全量历史索引

提交列表展示当前分支可达的提交，使用 `git log --date-order` 线性排序。Git
对象本身没有通用的 push 时间或“进入主分支时间”，因此界面显示 Committer Date，
并统一转换为 Mac 当前设置的时区。

## 当前 Demo

- 在同一窗口用顶部标签打开、切换和关闭多个本地 Git 仓库
- 线性提交列表、搜索和提交详情
- 本地分支、远程分支、Tag、Worktree 侧栏
- 双击本地或远程分支只预览提交记录；切换分支仅通过右键菜单执行
- Fetch、Push、新建分支、新建 Worktree
- 提交右键：
  - 复制 Hash
  - Cherry-pick
  - Revert
  - 在提交处创建分支或 Worktree
  - 移除最新提交并保留文件修改
  - 压缩最近两条提交
- 分支右键：
  - Switch
  - 创建 Worktree
  - 设置 upstream
  - Push
  - Force push with lease
  - 从远程分支创建本地跟踪分支
- 每个按钮和右键命令都有 Tooltip、用途说明和简单例子
- 所有界面字符串外置；当前提供简体中文和英文

历史改写前会检查 HEAD、父提交和工作区状态，并创建：

```text
refs/gitdeck/undo/<timestamp>-<short-oid>
```

用作恢复入口。Demo 不提供裸 `--force`，只提供 `--force-with-lease`。

## 构建

需要：

- Apple Silicon Mac
- macOS 14 或更高版本
- Swift 6 / Xcode Command Line Tools
- Rust stable（推荐 rustup）

```bash
git clone https://github.com/HaojieHuang-Ryan/gitdeck.git
cd gitdeck
./scripts/build-app.sh
```

生成：

```text
dist/GitDeck.app
```

本地构建使用 ad-hoc 签名，仅用于 Demo。

## 运行

直接弹出目录选择：

```bash
./scripts/run-demo.sh
```

打开指定仓库：

```bash
./scripts/run-demo.sh /path/to/repository
```

也可以一次打开多个仓库标签：

```bash
./scripts/run-demo.sh /path/to/web /path/to/api
```

如需使用自定义 Git，可直接运行可执行文件并设置：

```bash
GITDECK_GIT_PATH=/opt/homebrew/bin/git \
  ./dist/GitDeck.app/Contents/MacOS/GitDeck /path/to/repository
```

## Demo 边界

- 首次最多加载 500 条提交，尚未实现滚动游标分页。
- “移除提交”和“压缩提交”只允许操作当前 HEAD，避免 Demo 直接执行任意交互式 Rebase。
- Fetch/Push 禁用了终端密码提示；完整产品应增加原生 AskPass 窗口。
- 当前提交详情加载 metadata 和 changed-file stat，尚未实现按块加载完整 Diff。
- 国际化基础设施覆盖全部界面字符串，但 Demo 只附带中英文翻译。
