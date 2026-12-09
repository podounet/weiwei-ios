# iOS 编译验证说明（无 Mac 环境的替代路径）

> 当前开发机为 Windows，无法直接运行 Xcode。下面三种方式任选其一完成「编译验证」。

## 方式 A：Mac 本地（推荐，最快）

```bash
brew install xcodegen
cd apps/ios-native
xcodegen generate
xcodebuild -project WeiWeiNative.xcodeproj -scheme WeiWeiNative \
  -sdk iphonesimulator -configuration Debug build
```

模拟器编译可验证语法/API 错误；真机验证美颜、连麦、直播（模拟器无摄像头/麦克风）。

## 方式 B：GitHub Actions（无 Mac 电脑时）

仓库已带 `.github/workflows/ios-build.yml`，推到 GitHub 后：
1. Settings → Actions → 允许 workflows；
2. 手动触发 `Build iOS (unsigned IPA)`；
3. 完成后下载 artifact `WeiWeiNative-unsigned-ipa`。
可验证编译；签名上架仍需 Apple 账号。

## 方式 C：租用云 Mac（按小时计费）

- AWS EC2 mac 实例 / MacStadium / 阿里云 Mac；
- 装 Xcode 15 → 按方式 A 编译。

## 已知 API 风险点（首次编译如报错，按行调整）

| 文件 | 可能问题 | 处理 |
|---|---|---|
| `CameraBeautyPipeline.swift` | `RTCCVPixelBuffer`/`RTCVideoFrame` 构造参数随 WebRTC 版本变化 | 按报错调整初始化参数 |
| `GroupCallViewController` / `LiveRoomViewController` | `RTCMTLVideoView` 是否包含在 SPM 包 | 若缺失改用 `RTCEAGLVideoView` |
| `pc.offer(for:)` / `setLocalDescription` | 新版 WebRTC 可能提供 async 版本 | 按编译提示选择回调或 async |
| `AVPlayerViewController` / `AVAudioSession` | 需要 `import AVKit` / `AVFoundation` | 补 import |
| `BeautyControlViewController` | `sheetPresentationController` 需 iOS 15+ | 已满足 deployment target 15.0 |

## 验证清单（模拟器/真机）

1. 群通话：进入大房间 → 点「美颜」拖滑杆，画面应实时变化；点「降噪」切换；
2. 直播：开播/连麦后同样验证美颜面板；
3. 图片消息：点击全屏、双指缩放、双击放大、保存；
4. 视频消息：点击播放（AVPlayerViewController）、返回；
5. 语音消息：播放波形动画、长按转文字。

## v1.2 新增（2026-12，与 Android v5.61 对齐）

本轮新增文件（XcodeGen 的 `sources: WeiWeiNative` 会自动纳入，无需改 project.yml）：

| 文件 | 功能 |
|---|---|
| `ApiExtras+Parity.swift` | 预设 / 歌单 / 迁移包 / 迁移记录 / 口令备注 / 模板 云接口 |
| `Media/ImageGalleryViewController.swift` | 多图左右滑动、双指缩放、旋转、双击放大、长按保存/分享/设为壁纸/编辑 |
| `Media/ImageEditorViewController.swift` | 裁剪、涂鸦、马赛克、文字贴纸（拖动/缩放/旋转）、滤镜、亮度对比度、滤镜强度、撤销重做、预设（本地+云端） |
| `Media/VideoPlayerViewController.swift` | 倍速/长按 2x、字幕（SRT/VTT）、截图、GIF、可视化时间轴裁剪导出、音轨/字幕轨选择、播放列表连播、后台播放、进度与倍速记忆、音量亮度手势 |
| `Cloud/CloudSyncViewController.swift` | 预设/歌单/迁移记录/口令备注/模板云同步、迁移包导出/导入/二维码 |

接线改动：

- `UI/ChatViewController.swift`：图片点击 → 多图浏览；视频点击 → 播放列表播放器（当前会话全部视频）；
- `UI/SettingsViewController.swift`：新增「云端同步与迁移」入口。

编译注意事项：

- 新增代码使用 iOS 15+ API（`AVAssetImageGenerator.generateCGImagesAsynchronously`、`playImmediately(atRate:)`、`UIDocumentPickerViewController(forOpeningContentTypes:)`）；
- 视频播放器音量手势使用 `MPVolumeView`（已 `import MediaPlayer`），GIF 使用 `ImageIO` + `UniformTypeIdentifiers`；
- 授权：图片保存需要 `NSPhotoLibraryAddUsageDescription`，字幕选择走系统文档选择器无需额外授权；
- 本机无 macOS，无法执行 xcodebuild；Mac 上按本文开头三种方式编译，报错贴回即可修。

## v1.3 新增（2026-12）：语音对齐、迁移加密、单元测试

### 1) 语音浮层/播放动效对齐
- `VoiceRecorder`：录音浮层新增 5 根波形柱动画；切后台/来电自动取消录音并关闭浮层；`stop()` 清理定时器与通知监听；
- `ChatViewController`：录音中再次点麦克风 = 结束并发送（对齐 Android 切换行为）；
- 语音播放波形由 `MessageCell.startVoiceWave` 原地更新气泡文字，不触发 `reloadData`，无整页闪动。

### 2) 迁移包口令加密（与 Android 互通）
- 新增 `MigrationCrypto.swift`：PBKDF2-HMAC-SHA256（120000 次）+ AES-256-GCM，载荷 `{"v":1,"salt","iv","ct"}`；
- `CloudSyncViewController`：导出迁移包 / 生成二维码可选口令加密；导入时自动识别密文并弹口令框（最多 5 次）；
- 提供 `MigrationCryptoTests` 固定向量（由 Python cryptography 生成），验证与 Android 格式互通。

### 3) 单元测试 target 与 CI
- `project.yml` 新增 `WeiWeiNativeTests`（bundle.unit-test），并声明 `schemes.WeiWeiNative.test`；
- 测试文件：`WeiWeiNativeTests/MigrationCryptoTests.swift`、`WeiWeiNativeTests/MediaLogicTests.swift`；
- `.github/workflows/ios-build.yml` 新增 `unit-tests` job（macOS 14 + iPhone 15 模拟器），`build-ipa` 依赖测试通过。

本地运行测试：

```bash
cd apps/ios-native
xcodegen generate
xcodebuild test -project WeiWeiNative.xcodeproj -scheme WeiWeiNative \
  -destination 'platform=iOS Simulator,name=iPhone 15'
```
