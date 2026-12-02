# LensCue · 近镜提词

<img src="Support/AppIcon.png" alt="LensCue 应用图标" width="120">

录口播时，把稿子放到镜头旁。你读到哪一句，提词窗就跟到哪一句。

LensCue 是为手机录制口播设计的原生 macOS 提词器。手机负责拍摄，Mac 负责显示稿子和识别普通话。把悬浮窗拖到靠近手机镜头的位置，录制时视线就不用频繁在稿子和镜头之间来回切换。

[下载安装包](https://github.com/pitt2012/lenscue/releases/latest)

## 软件特点

- **普通话跟读**。通过 Mac 的麦克风实时识别你正在念的内容，按语音匹配稿件进度。
- **镜头旁的悬浮窗**。提词窗默认停在屏幕顶端并保持在其他窗口上方，可以拖动和调整大小，方便靠近手机镜头摆放。
- **当前句高亮**。当前句使用醒目的颜色，下面预览后续内容。录制时可以调整字号，也能用窗上的箭头手动切到上一句或下一句。
- **在 Mac 上识别**。使用 Apple Speech 的普通话模型，无需第三方 API 或 API Key。首次使用可能需要联网下载系统语音模型。

## 安装和使用

需要 **Apple 芯片的 Mac**，系统为 **macOS 26 或更新版本**。

1. 在 [Releases](https://github.com/pitt2012/lenscue/releases) 下载 `LensCue-0.1-macOS-arm64.dmg`。
2. 打开磁盘映像，把「近镜提词」拖进「应用程序」。推出磁盘映像后，从「应用程序」启动。
3. 粘贴口播稿，点击「打开提词窗」。首次使用跟读时，允许访问麦克风。如果系统正在下载普通话模型，等到窗口显示「普通话跟读中」再开始。
4. 把悬浮窗拖到手机镜头旁，调整到看得清的字号，开始录制。

当前安装包使用临时签名。下载后如果 macOS 阻止打开，请先确认安装包来自此仓库，再前往「系统设置 → 隐私与安全性」查找「仍要打开」。也可用下面的方法从源码本地构建。 [Apple 的打开应用说明](https://support.apple.com/zh-cn/102445)

## 从源码运行

项目使用 Swift 6.2、Swift Package Manager、AppKit 和 Apple Speech。需要安装带有 macOS 26 SDK 的 Xcode 或 Command Line Tools。

```sh
git clone https://github.com/pitt2012/lenscue.git
cd lenscue
./script/build_and_run.sh
```

脚本会构建、签名并启动 `dist/近镜提词.app`。只想生成应用包时，运行 `./script/build_and_run.sh --build`。
