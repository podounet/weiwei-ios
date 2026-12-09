# 微维 iOS 原生客户端 · Mac 接手开发指南

> 这份代码就是完整可开发的原生 iOS 工程：拿到任意一台 Mac，按下面步骤即可编译、真机运行、继续改代码。服务端不用动，直接用现有 `https://im.wivcc.xyz`。

## 1. 环境要求

| 项 | 要求 |
|---|---|
| Mac | Apple Silicon 或 Intel 均可（macOS 13.5+，推荐 14/15） |
| Xcode | 15.0 及以上（App Store 安装，首次打开同意协议、安装模拟器组件） |
| 命令行工具 | `xcode-select --install` |
| XcodeGen（二选一） | `brew install xcodegen`（推荐）；不装则看第 5 节手动建工程 |
| 网络 | 首次需联网从 GitHub 拉取 WebRTC SPM 包（约 100+ MB） |
| 真机 | iPhone + 数据线；Apple ID（免费）或开发者账号 |

## 2. 拿到代码

把 `weiwei-ios-native-source.zip` 拷到 Mac（或用 `scp` 从服务器拉 `/opt/imchat/apps/weiwei-ios-native-source.zip`），解压后目录结构：

```
ios-native/
├── project.yml
├── README.md
├── MAC-HANDOFF.md            ← 本文件
├── .github/workflows/ios-build.yml
├── scripts/BUILD_WITHOUT_MAC.md
└── WeiWeiNative/
    ├── AppDelegate.swift / SceneDelegate.swift / AppState.swift
    ├── Api.swift / WsClient.swift / AppConfig.swift / Session.swift
    ├── Model/Models.swift
    ├── UI/Theme.swift / Cells.swift
    ├── UI/LoginViewController.swift / MainViewController.swift
    ├── UI/ChatViewController.swift / CallViewController.swift
    ├── Info.plist / PrivacyInfo.xcprivacy
    ├── Base.lproj/LaunchScreen.storyboard
    └── Assets.xcassets
```

## 3. 生成工程并运行

```bash
cd ios-native
brew install xcodegen        # 如未安装
xcodegen generate            # 生成 WeiWeiNative.xcodeproj
open WeiWeiNative.xcodeproj
```

Xcode 里：

1. 左侧选 `WeiWeiNative` target → **Signing & Capabilities**：
   - Team 选你自己的 Apple ID（免费账号即可真机调试，7 天有效）；
   - Bundle Identifier 若被占用，改成 `xyz.wivcc.weiwei.<你的后缀>`。
2. 等待 **Package Dependencies** 自动下载 WebRTC（Xcode 顶部进度条，或 File → Packages → Resolve Package Versions）。
3. 顶部选择真机（iPhone）或模拟器 → 点 Run。
4. 首次在手机上打开：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书。
5. 允许相机/麦克风权限，用现有账号登录。

模拟器无法测试摄像头/麦克风通话，**语音视频必须用真机**。

## 4. 首次编译可能遇到的问题

| 现象 | 处理 |
|---|---|
| SPM 拉 WebRTC 超时 | 挂代理重试；或 `git config --global url."https://ghproxy.com/https://github.com".insteadOf "https://github.com"` 后 File → Packages → Reset Package Caches |
| `Cannot find 'RTCMTLVideoView'` 等 WebRTC 符号 | 确认 Package 已 resolve 成功、Target 的 Frameworks 里有 WebRTC；清理 DerivedData 重编译 |
| WebRTC 版本 API 差异报错 | 本项目按 stasel/WebRTC 126 示例编写；把报错发给我，我按你本机版本改（也可在 `project.yml` 里调整 `from: "126.0.0"`） |
| 真机签名失败 | Team 未选、Bundle ID 被占用、设备未信任；免费账号 7 天需重签 |
| 相机黑屏/无声音 | 检查 Info.plist 权限文案、系统设置里 App 权限、模拟器不支持 |

## 5. 不想用 XcodeGen 时手动建工程

1. Xcode → File → New → Project → iOS App，名字 `WeiWeiNative`，Interface 选 Storyboard/Code 均可，语言 Swift。
2. 删除模板的 `ContentView`/`Main.storyboard`，把 `WeiWeiNative/` 下所有 `.swift`、`Info.plist`、`Assets.xcassets`、`Base.lproj/LaunchScreen.storyboard`、`PrivacyInfo.xcprivacy` 拖入 target（勾选 Copy if needed）。
3. File → Add Packages → 输入 `https://github.com/stasel/WebRTC`，版本选 126.x 及以上，加到 target。
4. Build Settings：`Info.plist File` 指到 `WeiWeiNative/Info.plist`；`Asset Catalog App Icon Name = AppIcon`；`Other Linker Flags` 加 `-ObjC`。
5. 编译运行。

## 6. 后续开发约定

- 服务器地址：`WeiWeiNative/AppConfig.swift`（`baseURL` / `wsURL`）。
- 协议与 Web/Android 端完全一致：REST 见 `Api.swift`，WS 事件见 `WsClient.swift` 与 `CallViewController.onWsEvent`。
- 通话信令：`call:invite/accept/reject/offer/answer/ice/hangup`，字段与 H5 端一致；改服务端时三端同步。
- 摄像头切换/画面切换在 `CallViewController`：`switchCamera()` / `toggleSwap()`，改交互只动这里。
- 改完代码建议先 `xcodebuild -scheme WeiWeiNative -sdk iphonesimulator build` 过一遍编译，再真机验证。

## 7. 交付物

- 源码包：`weiwei-ios-native-source.zip`（本目录同级）
- 服务器备份：`/opt/imchat/apps/weiwei-ios-native-source.zip`
- 官网：https://www.wivcc.xyz （iOS 卡片已标注源码完成、签名后开放）
