# 微维 iOS 原生客户端（源码工程）

> 完整原生 iOS 工程（UIKit + 原生 WebRTC），功能对齐 Android/Web：
> 登录、会话列表、聊天（文本/图片/语音/视频消息、已读、语音转文字入口）、
> 1v1 语音/视频通话（WebRTC 原生）、朋友圈、通讯录、钱包入口、设置等。
>
> 本机为 Windows，无 Xcode，无法在此编译；代码可直接拷贝到任意 Mac 上构建。

## 一、目录结构

```
ios-native/
├── project.yml                  # XcodeGen 工程描述（推荐）
├── MAC-HANDOFF.md              # Mac 接手开发完整说明（必读）
├── README.md
├── .github/workflows/ios-build.yml   # GitHub Actions 构建未签名 IPA
├── scripts/BUILD_WITHOUT_MAC.md
└── WeiWeiNative/
    ├── AppDelegate.swift / SceneDelegate.swift / AppState.swift
    ├── Api.swift / WsClient.swift / AppConfig.swift / Session.swift
    ├── Model/Models.swift
    ├── UI/
    │   ├── Theme.swift / Cells.swift
    │   ├── LoginViewController.swift
    │   ├── MainViewController.swift
    │   ├── ChatViewController.swift
    │   └── CallViewController.swift     # 原生 WebRTC 1v1 通话
    ├── Info.plist
    ├── PrivacyInfo.xcprivacy
    ├── Base.lproj/LaunchScreen.storyboard
    └── Assets.xcassets
```

另附 `WeiWei/`（WKWebView 混合壳）作为备用方案，不参与默认构建。

## 二、在 Mac 上构建（推荐 XcodeGen）

```bash
brew install xcodegen
cd apps/ios-native
xcodegen generate            # 生成 WeiWeiNative.xcodeproj
open WeiWeiNative.xcodeproj
```

Xcode 中：
1. 选择 `WeiWeiNative` target → Signing & Capabilities → Team 选你的 Apple ID；
2. 如 Bundle ID 被占用，改为 `xyz.wivcc.weiwei.<后缀>`；
3. 等待 Swift Package `stasel/WebRTC` 下载完成（约 100+ MB）；
4. 选择真机运行（模拟器没有摄像头/麦克风，通话需真机）。

命令行构建未签名 App：

```bash
xcodebuild -project WeiWeiNative.xcodeproj -scheme WeiWeiNative \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

详细排错、手动建工程、签名说明见 [`MAC-HANDOFF.md`](MAC-HANDOFF.md)。

## 三、依赖

| 依赖 | 说明 |
|---|---|
| `stasel/WebRTC` 126.x（SPM） | 提供原生 WebRTC（通话） |
| 无其他第三方库 | 网络/WS/JSON 均用系统 Foundation |

## 四、服务端

直接连 `https://im.wivcc.xyz`，账号体系与 Android/H5 完全一致，无需改服务端。
地址配置见 `WeiWeiNative/AppConfig.swift`。

## 五、权限

`Info.plist` 已声明：相机、麦克风、相册读写、面容 ID；`PrivacyInfo.xcprivacy` 提供隐私清单。

## 六、上架 / 分发

- App Store：Xcode → Product → Archive → Distribute App；
- 内测：用 TestFlight（需付费开发者账号）或免费账号真机 7 天签名；
- GitHub Actions 可产出未签名 IPA（见 workflow）。

## 七、本轮补齐的页面（源码已写入 WeiWeiNative/UI/）

| 文件 | 能力 |
|---|---|
| `UI/MomentsViewController.swift` | 朋友圈：时间线分页、发布文字/图片、点赞、评论、下拉刷新 |
| `UI/WalletViewController.swift` | 钱包：余额/VIP、充值下单、提现申请、订单与流水 |
| `UI/SettingsViewController.swift` | 设置：通知跳转、深色模式说明、清理缓存、关于、退出登录 |
| `VoiceRecorder.swift` + `ChatViewController` | 原生语音录制：浮层「结束并发送/取消」，上传后发送语音消息 |
| `UI/GroupCallViewController.swift` | SFU 群通话：获取 sfu token、WSS 信令（offer/answer/ice/roster）、发布音视频、多路远端宫格、静音/摄像头/翻转/挂断 |
| `ApiExtras.swift` | 上传、任意类型消息、朋友圈、钱包、群通话/SFU token 接口 |
| `MainViewController` | 新增「发现」Tab：朋友圈 / 钱包 / 设置 / 微维直播入口 |

> 语音/视频通话与群通话都依赖真机（模拟器没有摄像头/麦克风）。
> 代码按 iOS 15 + stasel/WebRTC 126 API 编写，首次在 Mac 编译若有少量 API 差异，按报错行调整即可。

## v1.2 功能对齐 Android（2026-12）

- 图片：多图浏览（滑动/缩放/旋转/长按菜单）、图片编辑（裁剪、涂鸦、马赛克、文字贴纸、滤镜、亮度对比度、滤镜强度、撤销重做、预设本地+云端）
- 视频：倍速与长按 2x、字幕、截图、GIF、可视化时间轴裁剪导出、音轨选择、播放列表连播、后台播放、进度/倍速记忆、音量亮度手势
- 云端：图片预设、视频歌单、迁移记录（含按条续传）、口令备注、备注模板、迁移包二维码与导入导出
- 入口：设置 →「云端同步与迁移」

源码文件见 `WeiWeiNative/Media/` 与 `WeiWeiNative/Cloud/`。

## v1.3（2026-12）

- 语音浮层与播放动效对齐 Android（波形动画、切后台自动取消、录音按钮切换发送）；
- 迁移包口令加密（PBKDF2-HMAC-SHA256 + AES-256-GCM），与 Android 格式互通；
- 新增 XCUITest/单元测试 target（MigrationCryptoTests、MediaLogicTests）与 CI unit-tests job。
