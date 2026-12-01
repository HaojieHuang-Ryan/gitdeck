# GitDeck 开发与实现说明

本文记录 GitDeck 的完整功能行为、构建、常驻滚动版和开发自动化细节。产品概览见根目录 [README](../README.md) / [中文 README](../README.zh-CN.md)。

## 技术路线

- AppKit 原生窗口：`NSTableView`、`NSOutlineView`、`NSMenu`
- Swift 薄 UI 层：窗口、菜单、Tooltip、本地化
- Rust 核心：仓库读取、命令注册、安全预览、Git 操作和恢复引用
- 系统 Git：兼容用户现有的 hooks、SSH、签名和配置
- 无 WebView、无提交关系图、无数据库、无全量历史索引

提交列表展示当前分支可达的提交，使用 `git log --date-order` 线性排序。Git
对象本身没有通用的 push 时间或“进入主分支时间”，因此界面显示 Committer Date，
并统一转换为 Mac 当前设置的时区。列表在最近一分钟显示“刚刚”、最近一小时显示
“N 分钟前”，更早显示“今天 HH:mm”“昨天 HH:mm”或月日和时间，跨年补年份；
时间列每分钟刷新，悬停显示含秒和时区的完整时间，提交详情保留绝对时间。

## 当前 Demo

- 在同一窗口用顶部 Repo Radar 状态卡打开、切换和关闭多个本地 Git 仓库；卡片展示当前
  分支、工作区干净状态、相对 upstream 的领先与落后数量、是否需要 Push、最近 Fetch
  距今时间和 Worktree 数量，并支持横向滚动。App 回到前台时会完整刷新当前仓库、轻量
  刷新其他已打开仓库；最近 Fetch 时间取共享仓库各 Worktree `FETCH_HEAD` 中的最新时间
- 线性提交列表、搜索，以及按身份、说明、变更概览和文件增删分组的提交详情；搜索框除
  筛选已加载提交外，还会在下拉框中分类展示分支、Worktree、提交和提交者，分支与
  Worktree 支持贪心匹配，选择后执行对应的定位或筛选操作；普通提交
  不再交替变色，统一使用系统文本背景（浅色外观为白色），相对 upstream 独有的领先与
  落后提交分别使用浅绿色和浅蓝色背景；预览远程跟踪分支时沿用对应本地分支的比较视角
- 提交列表的作者列加粗当前仓库有效 `user.email` 匹配的作者（邮箱忽略 ASCII 大小写）；
  未配置邮箱时按非空 `user.name` 精确匹配。配置沿用 Git 的全局、仓库、Worktree 和
  条件 include 优先级，每次读取历史重新判定；App 内保存 Git 身份后刷新当前仓库。
  设置中的额外作者名单按名称精确匹配，可逐行粘贴批量添加、用 Command/Shift 多选删除，
  自动去除空行、首尾空格和重复项；保存后对全部仓库生效。名单仅保存在本机，默认为空，
  删除后不会自动补回；动态 Git 身份匹配始终保留。这仅是作者显示规则，不代表提交来源于
  本机，也不是身份认证
- 选择提交后先显示作者、时间和说明，再异步补齐文件统计；文件列表按可见行创建控件，
  大量文件在独立滚动区浏览。统计失败时保留提交信息并可重试；重复选择复用内存中的详情，
  缓存最多保留 32 项、按约 16 MiB 成本限制，仓库刷新后失效；快速切换会取消过期排队请求，
  已开始的读取完成后不会覆盖新选择。引用标签使用当前提交列表的数据
- 本地分支、远程分支、Tag、Worktree 侧栏；本地分支和 Worktree 使用蓝色向下、绿色向上
  箭头显示相对 upstream 的落后与领先提交数
- 本地和远程分支都按 `/` 前缀显示为可展开的目录树，例如本地 `feature/login` 显示在
  `feature` 下，远程 `origin/feature/login` 显示在 `origin → feature` 下；叶子行只显示
  最后一段名称，悬停可查看完整分支名，搜索可展开目录并定位分支；刷新和切换仓库时保留
  各自的目录展开状态。远程默认分支的 `HEAD` 符号指针不作为普通分支显示；远程分支右键可
  持久化添加或取消星标。分支树每层均按“星标分支 → 文件夹 → 普通分支”排列，
  各组内部按名称排序
- 侧栏、提交列表和详情面板可拖动分隔线调整宽度，并保留最小可用宽度
- 双击本地或远程分支只预览提交记录；切换分支仅通过右键菜单执行
- App 重新获得焦点时自动刷新当前仓库；外部删除正在预览的分支或 Tag 后自动回到当前
  分支，外部增删的分支和 Worktree 也会从侧栏同步
- 正常重开 App 时恢复全部仓库页签、页签顺序和当前选中的仓库；手动选择的界面语言、
  面板宽度、定时 Fetch、Fetch/Rebase 模式和远程分支星标也会按原配置恢复
- 顶部“获取”使用紧凑的分段按钮：左侧执行当前模式，右侧箭头菜单可为每个代码仓分别
  选择仅 Fetch，或只 Fetch 当前分支的远程 upstream 后再 Rebase；组合模式不更新其他
  远程分支和 Tag，执行前展示影响并显式确认
- Push、新建分支、新建 Worktree
- 左下角齿轮、App 菜单“设置…”和 Command+, 打开同一设置面板，集中管理外观、作者加粗、
  Git 身份和当前仓库的定时 Fetch。保存后生效，取消不保存草稿；未打开仓库时仍可设置
  外观、作者名单和全局 Git 身份
- 界面只有一个字号设置，默认正文 13pt，可选 11–18pt；辅助文字比正文小 1pt，大标题比正文
  大 3pt。正文覆盖列表、分支、文件路径、按钮和输入框，保留字重和必要的等宽字体，行高、
  输入框与主要容器高度同步调整；系统菜单、原生弹窗标题/按钮及文件选择器保持 macOS 样式。
  主窗口可用 Command+（也支持 Command=）和 Command- 每次增减 1pt，立即更新并保存，
  也可从“显示”菜单操作；达到 11/18pt 边界时对应操作禁用。模态设置或确认弹窗打开时不
  改变主窗口字号。字号与作者名单使用现有 UserDefaults 偏好域，全局跨仓库保存，常驻版更新后保留
- 定时 Fetch 仍按每个代码仓分别保存启用状态和整数分钟间隔，分别显示下一次 Fetch 时间，
  默认启用且互不影响；只改外观或作者名单不会重置定时 Fetch
- Git 身份可修改全局或当前仓库的 `user.name` 与 `user.email`；项目配置严格读取 `--local`，
  未配置时输入框保持为空，不显示继承的全局值；只有修改过的身份范围才会写入 Git 配置
- 提交右键：
  - Cherry-pick
  - Revert
  - 在提交处创建分支或 Worktree
  - 移除最新提交并保留文件修改
  - 按住 Command 可切换选择多条提交，按住 Shift 可连续选择一段提交
  - 将从 HEAD 开始、沿第一父提交连续的多条所选提交压缩为一条。若 hook 或签名失败，
    GitDeck 在原分支、暂存内容和已跟踪文件仍匹配时恢复原 HEAD。若检测到并行修改，
    弹窗提供原提交的恢复引用，保留当前状态供检查
- 分支右键：
  - 复制完整分支名称（保留 `/` 前缀；远程分支保留 `origin/` 等远程名）；侧栏选中分支后
    也可按 Command+C 复制，例如 `codex/pool-account-oauth-status`
  - Switch
  - 创建 Worktree
  - 设置 upstream
  - 将落后的本地分支 Rebase 到 upstream。侧栏与顶部 Fetch + Rebase 均展示一次影响确认。
    GitDeck 创建恢复引用，在独立的 detached Worktree 中重放提交。成功后再次核对目标分支、
    上游及原工作树，并仅更新所选分支。已签出的工作树需保持已跟踪文件干净；未跟踪文件可保留，
    文件路径冲突会阻止回写。重放失败时原工作树保留原状；遇到并行变更或清理失败时，
    错误提示给出临时工作树与恢复引用，供检查后处理。临时检出需要额外磁盘空间
  - Push 和 Force push with lease 仅推送已确认的提交到配置的 upstream 分支。
    确认时显示来源、目标和远程跟踪提交。普通 Push 仅允许快进，强推要求远端仍指向确认时的提交。
    独立 pushRemote、默认推送映射及自动跟随 Tag 均不扩大该操作范围
  - 从远程分支创建本地跟踪分支
  - 安全删除已经合并的非当前本地分支；已在其他 Worktree 签出的分支不允许删除
  - 删除远程分支（使用 lease，远端存在未获取更新时拒绝删除）
- Tag 和 Worktree 右键可删除；当前、锁定、缺失或存在修改的 Worktree 不允许删除。
  删除前会清点全部未跟踪文件（含 Git 忽略的文件），显示数量和示例；移走本地独有文件后才可删除
- Worktree 右键可将其签出的本地分支 Rebase 到 upstream，并沿用相同的自动回滚规则
- 本地分支、远程分支、Tag 和 Worktree 删除都需要连续两次确认；删除后保留侧栏目录
  展开状态和删除位置附近的滚动位置
- 除顶部仓库标签外，操作按钮和右键命令都有 Tooltip、用途说明和简单例子；不可用的
  Rebase 命令会在菜单中直接显示禁用原因
- 所有界面字符串外置；当前提供简体中文和英文

命令从预览到执行绑定在原仓库和工作树，执行前复核 HEAD、分支和操作目标。失效的确认需要重新预览。
历史改写和删除前会创建：

```text
refs/gitdeck/undo/<timestamp>-<short-oid>
```

用作恢复入口。操作结果展示摘要与恢复引用。失败提示保留 Git 子命令、可用的退出码和可识别的失败原因。
Git、远端和 hook 的原始输出可能包含凭证，因此不进入弹窗。预览显示的命令会隐藏提交正文、
URL 或凭证标记，并限制展示长度。跨语言接口解码失败时仅报告字段位置或错误类别。

Demo 不提供裸 `--force`，只提供 `--force-with-lease`。

## 构建

需要：

- Apple Silicon Mac
- macOS 14 或更高版本
- Swift 6 / Xcode Command Line Tools
- Rust stable（推荐 rustup）

```bash
git clone https://github.com/HaojieHuang-Ryan/gitdeck.git
cd gitdeck
./scripts/gitdeck-dev build release
```

如需更快的本地调试构建：

```bash
./scripts/gitdeck-dev build debug
```

生成：

```text
dist/GitDeck-<worktree-name>.app
```

构建默认最多使用 4 个并发 job，避免 Swift 和 Rust 同时占满全部 CPU。可以用
`--jobs N` 显式调整。不同 worktree 共用仓库级构建锁，因此多个 Agent 不会同时执行
高负载构建；每个 worktree 的 `.build/`、`rust-core/target/` 和应用产物仍相互隔离。
构建入口会在 Rust 静态库完成后重新链接 Swift 可执行文件，确保仅修改 Rust core 时
增量构建也会把最新核心打包进应用，同时保留 Swift 编译缓存。
应用名使用当前 worktree 目录名作为后缀，例如 worktree `sidebar-fetch-navigation` 会生成
`dist/GitDeck-sidebar-fetch-navigation.app`，便于在 Spotlight、Finder 和运行时区分不同
功能版本。开发包使用独立的 Bundle ID `com.haojiehuang.gitdeck.development` 和可执行文件名
`GitDeckDemo`，因此不会与常驻滚动版共享运行实例或偏好数据。`clean` 会删除当前 worktree
的完整 `dist/`；成功执行的 `finish --push-main` 会删除任务 worktree 与主 checkout 的完整
构建产物，不会留下本次开发会话生成的应用。

未配置证书时使用 ad-hoc 签名；这种签名在每次重建后可能再次触发 macOS 的
Documents 访问授权。长期本地开发按以下方式创建稳定的本机签名身份：

1. 打开“钥匙串访问”，选择“钥匙串访问 → 证书助理 → 创建证书”。
2. 名称填写 `GitDeck Local Development`，身份类型选择“自签名根证书”，证书类型
   选择“代码签名”，并勾选“让我覆盖默认值”。
3. 有效期建议设为 3650 天，其余密钥和扩展设置保留默认值，最后存入“登录”钥匙串。
4. 双击新证书，在“信任”中把“代码签名”设为“始终信任”；展开证书并确认其下方
   存在同名私钥。
5. 为当前 clone 配置证书名称：

```bash
git config --local gitdeck.codesignIdentity "GitDeck Local Development"
```

首次构建访问该私钥时，在钥匙串弹窗中选择“始终允许”。证书和私钥只保存在本机
钥匙串中，不提交到仓库。不要删除并重新创建该证书，否则 macOS 会把后续构建视为
新的签名身份。

## 本机常驻滚动版

首次从与最新 `origin/main` 相同、且应用源码没有未提交修改的 checkout 安装：

```bash
./scripts/gitdeck-dev install
```

安装器从已确认的 `origin/main` 提交导出源码，在独立的临时目录编译 Rust、Swift 并打包资源，
再对候选 release 运行签名验证和无窗口烟测。安装前再次获取主干，并核对提交、工作区应用源码和打包脚本。
常驻版保留产品 Bundle ID、本机签名和偏好域；Info.plist 记录来源提交、release 配置、rolling 渠道和安装标识。

`install` 与 `finish --push-main` 使用同一更新流程。多个 clone 更新同一个
`~/Applications/GitDeck.app` 时按安装位置加锁。更新前若应用正在运行，安装器先记下重启意图，
请求旧版正常退出，再在同一卷上原子交换新旧应用。首次安装直接移动已签名的候选包。
更新前未运行时，完成安装即结束；原本运行时，新版必须确认全部已保存仓库页签按原顺序恢复，
并恢复当前选中的页签。已保存的空会话也会保留，首次升级没有历史会话时使用主 checkout。

升级期间，旧包和重启记录暂存在 `~/Applications/.GitDeck-update/`。
若启动失败、仓库临时不可用或恢复超时，修复原因后重跑原命令即可续办。若主干已包含更新的修复版本，安装器会保留原会话并改用新版本重试。收到对应新版进程的恢复回执后才移除旧包；
`finish` 随后清理任务工作区和主 checkout 的构建产物。遇到符号链接或身份不符的应用，安装器会停止。

## 打包与发布

```bash
./scripts/gitdeck-dev package
```

`package` 要求应用源码和打包脚本没有未提交修改，从当前 HEAD 用 `git archive` 导出到临时目录后
完整构建 release，生成：

```text
dist/release/GitDeck.app
dist/GitDeck-<版本>-macOS-arm64.zip
dist/GitDeck-<版本>-macOS-arm64.zip.sha256
```

版本号唯一来源是 `app/Info.plist` 的 `CFBundleShortVersionString`。发布包使用产品 Bundle ID 和可执行文件名
`GitDeck`，`GitDeckBuildChannel` 为 `release`，不写入安装标识。无论本机是否配置
`gitdeck.codesignIdentity`，发布包都固定使用 ad-hoc 签名、不经 Apple 公证；Rust 构建会把源码目录和用户主目录
重映射为通用前缀，可执行文件若仍含本机路径则打包失败。打包后先运行无窗口 smoke check，再压缩。

`.github/workflows/release.yml` 在 `macos-15` runner 上调用同一条命令：

- 推送 `v<版本>` tag：先核对 tag 与 `app/Info.plist` 版本一致，再打包、上传 workflow artifact，
  并用 `.github/release-notes.md` 加自动生成的变更说明创建 GitHub Release。
- 手动运行（workflow_dispatch）：只打包并上传 artifact，不创建 Release，用于验证发布流程。

发布新版本的步骤：在任务中修改 `app/Info.plist` 版本号并经 `finish --push-main` 进入 `origin/main`，
再对该提交创建并推送 `v<版本>` tag。`v0.1.0` 早于该 workflow，是手动打包上传的。

## 运行

直接弹出目录选择：

```bash
./scripts/gitdeck-dev demo
```

`demo` 默认使用增量 debug 构建。当前 worktree 的 Demo 已在运行时会复用同一个实例，
通过 macOS 打开事件传入新的仓库；修改代码后先关闭它，再次运行命令即可重建。开发 Demo
之间仍保持单实例，但可以和 `~/Applications/GitDeck.app` 同时运行。

打开指定仓库：

```bash
./scripts/gitdeck-dev demo /path/to/repository
```

也可以一次打开多个仓库标签：

```bash
./scripts/gitdeck-dev demo /path/to/web /path/to/api
```

如果仓库路径可能以 `-` 开头，请在路径前使用 `--` 分隔脚本参数：

```bash
./scripts/gitdeck-dev demo -- /path/to/repository
```

如需使用自定义 Git，可直接运行可执行文件并设置：

```bash
GITDECK_GIT_PATH=/opt/homebrew/bin/git \
  ./dist/GitDeck-*.app/Contents/MacOS/GitDeckDemo /path/to/repository
```

## 提交详情耗时诊断

```bash
./scripts/gitdeck-dev profile-details /path/to/repository 5
```

该命令构建 release 并在无窗口、禁止激活的 App 中，依次选择当前历史的前 N 条提交，
再重复一轮（N 默认 5，范围 1–50）。输出加载占位、metadata/文件统计的排队、FFI 读取
（含 JSON 解码）、主线程等待、控件布局，以及提交信息可用和整体完成的毫秒数。
此测量不包括屏幕实际绘制；首轮也不保证系统文件缓存为空。输出只含样本序号、文件数量
和耗时，不输出提交正文或身份信息。缓存命中时读取耗时为零。

诊断使用系统 Git 只读命令，不执行定时 Fetch、不保存诊断仓库页签，并禁止按需获取缺失
对象；读取失败返回非零退出码，120 秒未完成也以非零退出码结束。空仓库没有样本。

## 清理构建产物

统一清理 Rust 的 `rust-core/target/`、Swift 的 `.build/` 和打包输出 `dist/`：

```bash
./scripts/gitdeck-dev clean
```

该命令只清理当前 worktree 的产物，不会删除其他并行 Agent worktree 的缓存或
`~/Applications/GitDeck.app`。运行中的当前 Demo 会阻止清理，避免删除正在使用的
可执行文件。

## 开发自动化

`scripts/gitdeck-dev` 是唯一公开入口；运行 `./scripts/gitdeck-dev help` 查看完整命令。
提交前按实际 diff 执行所需检查：

```bash
./scripts/gitdeck-dev verify
```

应用 smoke 在一次性仓库中创建带文件的提交，使用禁止激活的无窗口应用读取仓库、历史、
提交信息和文件统计。读取成功后应用退出，读取失败或超时返回非零状态。多个 worktree 的构建
与 smoke 由仓库级锁控制资源并发。

用户明确授权当前任务 push 后，Agent 使用以下单一命令执行 fetch、rebase、验证、
push、并发更新重试；如果本机已经安装常驻滚动版，则在远端确认成功后先把它更新到最新
`origin/main`，原本正在运行时正常退出并重开新版、恢复全部仓库页签与当前页签，再清理
任务 worktree、主 checkout 的全部构建产物和本地任务分支：

```bash
./scripts/gitdeck-dev finish --push-main
```

任务或主 checkout 的 Demo 正在运行时，命令会在 push 前要求先关闭；常驻滚动版不会阻止
该流程，也不需要手动重启。冲突、验证失败、push 失败、常驻版更新或重启失败时会保留
任务 worktree，便于诊断和恢复；不会 force push `main`，也不会清理其他并行任务
worktree 的构建产物。

## Demo 边界

- 首次最多加载 500 条提交，尚未实现滚动游标分页。
- “移除提交”和“压缩提交”只允许操作当前 HEAD，避免 Demo 直接执行任意交互式 Rebase。
- Fetch/Push 禁用了终端密码提示；完整产品应增加原生 AskPass 窗口。
- 当前提交详情加载 metadata 和 changed-file stat，尚未实现按块加载完整 Diff。
- 国际化基础设施覆盖全部界面字符串，但 Demo 只附带中英文翻译。
