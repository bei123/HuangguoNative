<p align="center">
  <img src="./docs/app-icon.png" width="88" alt="黄果短剧图标">
</p>
<h1 align="center">黄果短剧</h1>
<p align="center">在 iPhone 上竖滑找剧，选集连看，下次打开接着播。</p>

<p align="center">
  <a href="https://github.com/bei123/HuangguoNative/releases/latest"><img alt="最新版本" src="https://img.shields.io/github/v/release/bei123/HuangguoNative?style=flat-square&amp;label=Release&amp;color=e99b22"></a>
  <a href="https://github.com/bei123/HuangguoNative/releases"><img alt="累计下载量" src="https://img.shields.io/github/downloads/bei123/HuangguoNative/total?style=flat-square&amp;label=Downloads&amp;color=475569"></a>
  <a href="./LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/badge/License-MIT-475569?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://github.com/bei123/HuangguoNative/releases/latest"><img alt="下载 iOS 未签名安装包" src="https://img.shields.io/badge/下载_iOS_版-未签名_IPA-ffb531?style=for-the-badge&amp;logo=apple&amp;logoColor=white"></a>
</p>
<p align="center">
  需要 <strong>iOS 26</strong> 或更新系统。安装包未签名，下载后需用自己的 Apple ID 重签。
</p>
<p align="center">
  <a href="#下载安装">安装说明</a> ·
  <a href="https://github.com/bei123/Huangguo-Short-Drama-App">Android 客户端</a> ·
  <a href="https://github.com/bei123/HuangguoNative/releases">更新日志</a> ·
  <a href="https://github.com/bei123/HuangguoNative/issues">反馈问题</a> ·
  <a href="#本地开发">本地开发</a>
</p>

## 主要功能

| 功能 | 使用体验 |
| --- | --- |
| 发现新剧 | 从热播榜、原创、上新和专题里挑剧，也可以按分类筛选或搜索剧名。 |
| 竖滑刷剧 | 上下滑动切换推荐，遇到喜欢的剧可以直接连看全集。 |
| 播放控制 | 长按倍速播放，详情页支持选集、评论和横屏全屏。 |
| 继续追剧 | 支持断点续播，登录后可查看观看历史、收藏短剧、点赞和关注。 |
| 灵动岛 | 刷剧连播和详情播放时，锁屏与灵动岛显示剧名、集数和进度，点按可回到播放页。 |
| iPhone Duo | 适配折叠、竖栏和折缝；宽屏时详情页可用分栏，避免内容落在折缝上。 |
| 外观 | 跟随系统浅色或深色模式。 |

## 下载安装

从 [最新 Release](https://github.com/bei123/HuangguoNative/releases/latest) 下载 `HuangguoNative-*-unsigned.ipa`。包**未签名**，需用自己的 Apple ID 重签后再装。建议使用**副号**，不要用主力 Apple ID。

本 App 最低 **iOS 26**。请用下方个人自签；TrollStore 等永久签不支持该系统。

| 方式 | 适合 | 说明 |
| --- | --- | --- |
| [爱思助手](https://www.i4.cn) | 有电脑、要省事 | 连接手机 → **工具箱 → IPA 签名** → Apple ID 签名并安装 |
| [牛蛙助手](https://www.ios222.com) | 想在手机上续签 | 首次用电脑装助手，之后可在手机里导入 IPA、生成个人证书并续签 |
| [Sideloadly](https://sideloadly.io) | Mac / Windows | 国际常用备选，USB 或无线安装 |

装好后：

1. **设置 → 通用 → VPN 与设备管理** → 信任对应开发者
2. 还需打开 **设置 → 隐私与安全性 → 开发者模式**（没有该项时，先装一次自签 App 再看）
3. 免费个人签大约 **7 天**过期、同设备大约 **3 个** App；到期用同一工具**续签**（不要先卸载，数据可保留）

需要更长有效期可自备付费开发者证书，或用 Xcode 本机开发证书装真机。

<details>
<summary>为什么安装包没有签名？</summary>

GitHub Actions 打出的是未签名 IPA，方便自行用 Apple ID 重签。推送 `v*` 标签或手动运行 [build-ipa.yml](./.github/workflows/build-ipa.yml) 会把安装包挂到 Release。

</details>

<details>
<summary>已经安装，如何更新？</summary>

下载新的未签名 IPA，用同一工具重新签名安装即可。续签或覆盖安装时不要先卸载，本地观看进度可以保留。免费个人签到期后也需要重新签名，否则无法打开。

</details>

<details>
<summary>安装后提示未受信任怎么办？</summary>

到 **设置 → 通用 → VPN 与设备管理** 信任对应开发者。若系统要求开发者模式，打开后再重启一次。

</details>

## 本地开发

本仓库使用 **SwiftUI** 开发 iOS 客户端。Android 版本由 [Huangguo-Short-Drama-App](https://github.com/bei123/Huangguo-Short-Drama-App) 独立维护。

| 项 | 要求 |
| --- | --- |
| Xcode | 27+（Liquid Glass 与 Duo 布局需要对应 SDK） |
| 部署目标 | iOS 26.0 |
| 机型 | iPhone、iPad；Duo 相关能力需对应机型或模拟器 |
| Bundle ID | `com.huangguo.native` |

```bash
open HuangguoNative.xcodeproj
```

选模拟器或真机 Run。版本号见 Xcode 工程中的 `MARKETING_VERSION`。

<details>
<summary>播放、缓存与线路</summary>

- **视频预加载**：刷剧页预热下一条，切集时优先用已准备好的播放器。
- **封面缓存**：封面解密后写入内存和磁盘；同一地址合并请求，最多同时处理 3 路。
- **线路选择**：启动时测速并选用可用线路，也可在「我的 → 线路切换」里手动更换。
- **播放回退**：主播放地址失败时，会尝试 HEVC / H.264 备选地址。
- **列表**：首页、分类、榜单、搜索等使用惰性列表或网格。

</details>

<details>
<summary>iPhone Duo 适配</summary>

布局集中在 `UI/HGDuoLayout.swift`，对齐 [针对 iPhone Duo 设计](https://developer.apple.com/cn/design/human-interface-guidelines/)：

- 按 Size Class 调整边距、海报条和列表缩略图
- 半折 / 全开时网格避开折缝，并偏好偶数列
- 竖栏出现时，刷剧操作放在对侧，避免挡住点赞和评论
- 宽屏详情页使用分栏，播放器高度随容器限制

日常浏览不锁死竖屏，见 `Core/AppOrientation.swift`。

</details>

<details>
<summary>本地打未签名包</summary>

```bash
xcodebuild -project HuangguoNative.xcodeproj \
  -scheme HuangguoNative -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=$(find build/DerivedData/Build/Products/Release-iphoneos -name '*.app' -maxdepth 1 | head -n 1)
mkdir -p build/Payload && cp -R "$APP" build/Payload/
( cd build && zip -r HuangguoNative-unsigned.ipa Payload )
```

也可以直接运行 `./scripts/build-unsigned-ipa.sh`。访问站点较慢时可开启网络代理。控制台里的 `PointerUI`、`nw_path_necp` 多为系统日志。

</details>

## 说明

本仓库提供客户端源码与未签名安装包，播放内容来自对应站点接口。请遵守当地法律法规，并自行承担重签安装与使用风险。

## 开源许可

项目代码采用 [MIT 许可证](./LICENSE)。
