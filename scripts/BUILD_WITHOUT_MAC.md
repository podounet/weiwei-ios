# 没有 Mac 时：用 GitHub Actions 云构建未签名 IPA，再在 Windows 上签名安装
#
# 步骤：
# 1. 把整个仓库（至少 apps/ios-native 目录）推到 GitHub。
# 2. 仓库 Actions 页面运行 “Build iOS (unsigned IPA)”，等待约 5–10 分钟。
# 3. 从 Artifacts 下载 WeiWeiNative-unsigned.ipa。
# 4. 在 Windows 上安装 Sideloadly（https://sideloadly.io/），连接 iPhone：
#    - 拖入 ipa，填写 Apple ID（免费账号即可）
#    - 点击 Start，Sideloadly 会自动签名并安装到手机
#    - 免费账号有效期 7 天，到期前用 Sideloadly 重新签名安装一次
# 5. 手机上首次打开：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书。
#
# 说明：
# - 免费 Apple ID 最多同时签 3 个 App、7 天有效；付费开发者账号（$99/年）可 1 年并可用 TestFlight。
# - 相机/麦克风、WebRTC 通话在 Sideloadly 签名的 App 内均可正常使用。
# - 若 GitHub Actions 不可用，也可租云 Mac（MacinCloud 等）按小时构建/真机调试。

set -euo pipefail
echo "本文件仅作说明；实际构建由 .github/workflows/ios-build.yml 在 macOS runner 完成。"
