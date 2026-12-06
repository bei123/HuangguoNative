# 黄果 · HuangguoNative

iOS 上的黄果短剧原生客户端（SwiftUI）。浏览、搜索、刷剧、播放，登录后可点赞 / 收藏 / 评论。面向 **iOS 26+**，并适配 **iPhone Duo**（折叠、竖栏、折缝）。CI 用 Xcode 27（xcode-27 runner）打未签名 IPA。

[![Release](https://img.shields.io/github/v/release/bei123/HuangguoNative?style=flat-square&label=release)](https://github.com/bei123/HuangguoNative/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/bei123/HuangguoNative/total?style=flat-square&logo=github)](https://github.com/bei123/HuangguoNative/releases)
[![License](https://img.shields.io/github/license/bei123/HuangguoNative?style=flat-square)](LICENSE)

[下载](#下载) · [功能](#功能) · [iPhone Duo](#iphone-duo) · [从源码运行](#从源码运行) · [相关](#相关)

## 下载

从 [Releases](https://github.com/bei123/HuangguoNative/releases/latest) 下载 `HuangguoNative-*-unsigned.ipa`。包**未签名**，需用自己的 Apple ID 重签后再装（建议用**副号**，勿用主力 Apple ID）。

本 App 最低 **iOS 26**，请用下方个人自签；TrollStore 等永久签不支持该系统。

| 方式 | 适合 | 说明 |
| --- | --- | --- |
| [爱思助手](https://www.i4.cn) | 有电脑、要省事 | 连接手机 → **工具箱 → IPA 签名** → Apple ID 签名并安装 |
| [牛蛙助手](https://www.ios222.com) | 想在手机上续签 | 首次用电脑装助手，之后可在手机里导入 IPA、生成个人证书并续签 |
| [Sideloadly](https://sideloadly.io) | Mac / Windows | 国际常用备选，USB 或无线安装 |

装好后：

1. **设置 → 通用 → VPN 与设备管理** → 信任对应开发者  
2. iOS 16+ 还需 **设置 → 隐私与安全 → 开发者模式**（没有该项时，先装一次自签 App 再看）  
3. 免费个人签大约 **7 天**过期、同设备大约 **3 个** App；到期用同一工具**续签**（不要先卸载，数据可保留）  

需要更长有效期可自备付费开发者证书 / 正规超级签服务，或用 Xcode 本机开发证书装真机。

推送 `v*` 标签或手动跑 GitHub Actions（`build-ipa.yml`）会产出未签名 IPA 并挂到 Release。

## 功能

- 首页：Banner、原创、精选、上新、热播、专题；海报评分与集数文案对齐 Android
- 发现：分类浏览，上拉加载
- 刷短剧：竖滑随机推荐；长按倍速（藏 UI）；进度预览；可连看全集
  - 下滑自动收起 Tab；左缘右滑可恢复底栏 / 退出连播；从其它入口 push 进来时支持系统侧滑返回
  - 画面铺满安全区，避免竖栏旁黑边
  - **Live Activity / 灵动岛**：刷剧连播与详情播放均可；剧名、集数、进度；点按回刷剧或详情
- 详情：简介 / 选集 / 评论 Tab；横屏全屏；断点续播；内屏可用分栏（避折缝）
- 搜索、榜单、专题、图文
- 登录后：历史（含吃瓜 / 漫剧）、收藏、点赞、关注、消息、换线路

## iPhone Duo

布局与交互集中在 `UI/HGDuoLayout.swift`，对齐 [针对 iPhone Duo 设计](https://developer.apple.com/cn/design/human-interface-guidelines/) / Preparing for Duo：

| 能力 | 说明 |
| --- | --- |
| Size Class 边距 | compact 16 / regular 24；海报条、专题条、列表缩略图随宽度缩放 |
| 折缝与网格 | 半折 / 全开偏好偶数列；网格可用宽扣除 `ReservedRegion.division` |
| 竖栏（Vertical controls） | Tab / 工具栏可竖排；刷剧操作轨与 HUD 放在竖栏对侧，避免挡住点赞评论 |
| Overlay Arrangement | 刷剧半折时 HUD 收纳到折缝另一侧半屏（或帐篷折下半屏） |
| 详情分栏 | regular 且足够宽时用 `ArrangementView` 避折缝；播放器高度随容器 16:9 封顶 |
| Sheet / Tab | Sheet 放置与 Tab 压缩行为按平台可用性修饰；刷剧沉浸时偏好工具栏项压缩 |

日常不锁死竖屏（见 `Core/AppOrientation.swift`）。

## 从源码运行

| 项 | 要求 |
| --- | --- |
| Xcode | 26+ |
| 部署目标 | iOS 26.0 |
| 机型 | iPhone 11 及更新（含 SE 第 2 代及更新）；Duo 相关能力需对应机型 / 模拟器 |
| Bundle ID | `com.huangguo.native` |

```bash
open HuangguoNative.xcodeproj
```

选模拟器或真机 Run。对接站点 `dx150-edge-v1` 加密网关；多域名测速、封面解密、播放进度等行为对齐 [Android 版](https://github.com/bei123/Huangguo-Short-Drama-App)。

本地打未签名包示例：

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

访问慢时可开 VPN。控制台里 `PointerUI` / `nw_path_necp` 等多为系统噪音。

## 相关

- Android 客户端：[Huangguo-Short-Drama-App](https://github.com/bei123/Huangguo-Short-Drama-App)（本仓库是正式 iOS 方案；Android 仓不以 iOS 为目标）

## License

[MIT](./LICENSE)
