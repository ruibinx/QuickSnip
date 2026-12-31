# QuickSnip · 轻截

English · [简体中文](README.zh-CN.md) · **[Download for Mac](https://github.com/ruibinx/QuickSnip/releases/latest)**

QuickSnip is a macOS menu bar app for screenshots and short screen recordings. Press **Control + Command + A**, drag a rectangle, then press **Return** to copy or **⌘S** to save a PNG. It works offline without a chat app or an account.

![QuickSnip selecting a region, with a red arrow, resize handles, pixel dimensions and the annotation toolbar](docs/selection.png)

## Install

1. Download the universal ZIP from [GitHub Releases](https://github.com/ruibinx/QuickSnip/releases/latest). It contains both Apple silicon and Intel builds. Screenshots require **macOS 14+** and recording requires **macOS 15+**.
2. Unzip the file, move **轻截.app** to Applications and open it. The interface is in Simplified Chinese.
3. Click **开启屏幕录制权限…** and allow **轻截** under **System Settings → Privacy & Security → Screen & System Audio Recording**. Quit and reopen the app if prompted.

The release is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Review [Apple’s guidance on opening downloaded apps](https://support.apple.com/en-us/102445) before proceeding. Each release includes a SHA-256 checksum.

## Capture and annotate

| Action | How |
| --- | --- |
| Start | Press **⌃⌘A** or choose **开始截图** from the menu bar. |
| Adjust | Drag inside to move, drag an edge to resize or use the arrow keys for precision. Each selection stays on one display. |
| Annotate | Draw rectangles, ellipses, arrows or freehand lines. Add text or pixelate an area. Click the color dot to change colors and press **⌘Z** to undo. |
| Copy | Click **复制**, press **Return** or **⌘C**, or double-click inside the selection in move mode. |
| Save | Press **⌘S** to choose a location for the PNG. |
| Cancel | Press **Esc** or right-click. |

Use **设置…** in the menu bar to change the shortcut. If another app already holds it exclusively, check the active shortcut there. Choose **登录时启动** to start QuickSnip at login.

## Record a region

Select an area at least 32 × 32 points, then press **⌘R** or click the video camera. The red border marks the live recording area. Click **停止** or press the capture shortcut again to stop and save a silent H.264 MP4.

The recording includes the pointer. Screenshot annotations, QuickSnip controls, microphone input and system audio are excluded. QuickSnip processes captures locally.

## Build and test

Use a Swift 6 toolchain with the macOS 15 SDK or later. The project has no external package dependencies.

```sh
./build.sh
open dist/轻截.app
swift test
```

Run `./build.sh --universal` to produce the dual-architecture ZIP and `SHA256SUMS.txt` in `dist/`. Run `QUICKSNIP_TEST_WINDOW=1 swift test` to also capture a test window and decode a short recording. These tests require a graphical session and screen recording permission for the test process.

After replacing an ad hoc signed build, macOS may retain the old permission entry. If QuickSnip still asks for permission, remove the old **轻截** entry from the recording list, add the installed app again and relaunch it.
