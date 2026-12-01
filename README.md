<p align="center">
  <img src="app/AppIcon.png" width="128" alt="GitDeck app icon">
</p>

<h1 align="center">GitDeck</h1>

<p align="center">
  A native, lightweight Git workbench for Apple Silicon Macs.<br>
  AppKit UI · Rust core · your system Git · no WebView
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

---

GitDeck is the Git client I build for my own daily work. It keeps several local
repositories open side by side, shows their state at a glance, and gives the
risky Git operations (rebase, squash, force push, deleting branches) a preview,
an explicit confirmation, and a recovery ref.

<p align="center">
  <img src="docs/images/screenshot.png" width="100%" alt="GitDeck window: Repo Radar tabs for three repositories, the branch and worktree sidebar, a linear commit list where main is 2 commits behind origin/main, and the commit detail panel">
</p>

> **Status:** personal tool, demo stage. [Download the latest release](https://github.com/HaojieHuang-Ryan/gitdeck/releases/latest) or build it from source.

## Highlights

- **Repo Radar.** One window, many repositories. Each tab card shows the current
  branch, clean/dirty state, ahead/behind counts against upstream, whether a push
  is pending, time since the last fetch, and worktree count. Tabs come back in the
  same order after a restart.
- **Fast, linear history.** Commits are listed with `git log --date-order` (no
  graph). Commits that are only on your branch or only on upstream are tinted.
  Commit details load in stages, so the message shows up first and file stats follow.
- **Branch, tag and worktree sidebar.** `feature/login` style names become a
  folder tree. You can star remote branches. Ahead/behind arrows sit next to each
  local branch and worktree.
- **One search box** for branches, worktrees, commits and authors.
- **Everyday operations** from context menus: switch, create branch or worktree,
  set upstream, cherry-pick, revert, undo the latest commit, squash, push, fetch, or
  fetch + rebase on upstream, with optional scheduled fetch for each repository.
- **Settings:** one font-size control (11–18 pt, ⌘+ / ⌘−), bold display for your
  own commits, and Git identity editing (global or per repository).
- **English and Simplified Chinese** UI. Every string is localized.

## Safety model

GitDeck is built on the assumption that a Git GUI should never surprise you.

| Rule | What it means in practice |
| --- | --- |
| Preview, then confirm | Cautious and destructive commands show their impact first. The confirmation is tied to the exact repository, worktree, HEAD and target, and everything is checked again right before it runs. |
| Always a way back | Before history is rewritten or anything is deleted, GitDeck writes `refs/gitdeck/undo/<timestamp>-<short-oid>`. |
| Rebase in isolation | Commits are replayed in a temporary detached worktree. Your branch moves only if the replay succeeds and nothing changed in the meantime. |
| No bare `--force` | Only `--force-with-lease`. A normal push must be a fast-forward. |
| Your Git, untouched | It runs the system `git` with argument arrays, never shell strings, so your hooks, SSH, signing and config keep working. Remote output that could contain credentials never reaches a dialog. |

## Architecture

```text
┌──────────────────────────────┐
│ Swift / AppKit (thin UI)     │  windows, menus, tooltips, localization
│ NSTableView · NSOutlineView  │
└──────────────┬───────────────┘
               │ C ABI (JSON envelope)
┌──────────────▼───────────────┐
│ Rust core                    │  repo discovery, reads, command registry,
│                              │  risk levels, previews, execution, undo refs
└──────────────┬───────────────┘
               │ argument arrays
┌──────────────▼───────────────┐
│ system git                   │  your hooks, SSH, signing, config
└──────────────────────────────┘
```

No database, no full-history index, no WebView, no second Git implementation.

## Install

1. Download `GitDeck-<version>-macOS-arm64.zip` from
   [Releases](https://github.com/HaojieHuang-Ryan/gitdeck/releases/latest), unzip it,
   and move `GitDeck.app` to `/Applications`.
2. The app is ad-hoc signed, not notarized by Apple, so macOS blocks the first launch.
   Open it once, then go to **System Settings → Privacy & Security** and click
   **Open Anyway**. Or run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/GitDeck.app
   ```

Requires an Apple Silicon Mac with macOS 14 or later.

## Build from source

Requirements: Apple Silicon Mac, macOS 14+, Swift 6 (Xcode Command Line Tools), Rust stable.

```bash
git clone https://github.com/HaojieHuang-Ryan/gitdeck.git
cd gitdeck
./scripts/gitdeck-dev build release     # → dist/GitDeck-<worktree-name>.app
./scripts/gitdeck-dev demo /path/to/repo # build (debug) and open a repository
```

Run `./scripts/gitdeck-dev help` to see every command. Builds that are not signed
with a certificate get an ad-hoc signature. For stable local signing, the
rolling install in `~/Applications`, profiling and the full behaviour spec, see
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (Chinese).

### Releases

`./scripts/gitdeck-dev package` builds the downloadable zip from the committed
HEAD: `dist/GitDeck-<version>-macOS-arm64.zip` plus a `.sha256` file. The version
comes from `CFBundleShortVersionString` in `app/Info.plist`. Pushing a matching
`v<version>` tag runs [the release workflow](.github/workflows/release.yml), which
packages the app on a macOS runner and publishes the GitHub Release.

## Current limits

- Loads the latest 500 commits; there is no pagination yet.
- Undo-commit and squash only work from the current HEAD. Interactive rebase is not supported.
- Fetch and push disable terminal password prompts, and there is no native AskPass window yet.
- Commit details show metadata and per-file stats, not the full diff.

## License

[MIT](LICENSE)
