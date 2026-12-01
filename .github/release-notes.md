### Install · 安装

1. Download `GitDeck-<version>-macOS-arm64.zip`, unzip it, and move `GitDeck.app` to `/Applications`.
   下载 zip，解压后把 `GitDeck.app` 拖进“应用程序”。
2. The app is ad-hoc signed and **not notarized**. On first launch, open it once, then go to
   **System Settings → Privacy & Security → Open Anyway**, or run:
   应用为 ad-hoc 签名，**未经 Apple 公证**。首次打开后到 **系统设置 → 隐私与安全性 → 仍要打开**，或在终端执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/GitDeck.app
   ```

Requires Apple Silicon and macOS 14+. Verify the download with the attached `.sha256` file.
需要 Apple Silicon 与 macOS 14+。可用附带的 `.sha256` 文件校验下载。
