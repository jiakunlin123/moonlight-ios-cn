<div align="center">

<img src="docs/images/icon.png" width="124" height="124" alt="NN远程 App Icon" />

# NN远程 (NNRemote)

**为 iPadOS 深度定制的 Mac 远程桌面与飞牛 NAS 客户端**

*Refined iPadOS / iOS Remote Desktop for macOS & fnOS — powered by Moonlight & Sunshine*

<p>
  <a href="https://github.com/jiakunlin123/nnremote/actions/workflows/build-ipa.yml">
    <img src="https://github.com/jiakunlin123/nnremote/actions/workflows/build-ipa.yml/badge.svg" alt="Build NNRemote IPA" />
  </a>
  <img src="https://img.shields.io/badge/Version-1.0.2%20(Build%203)-0A84FF?style=flat" alt="Version 1.0.2" />
  <img src="https://img.shields.io/badge/Platform-iPadOS%20%7C%20iOS-1D1D1F?style=flat" alt="Platform iPadOS / iOS" />
  <img src="https://img.shields.io/badge/Host-macOS%20Sunshine%20%2B%20fnOS-34C759?style=flat" alt="Host macOS + fnOS" />
  <a href="LICENSE.txt">
    <img src="https://img.shields.io/badge/License-GPL--3.0-blue?style=flat" alt="License GPL-3.0" />
  </a>
</p>

</div>

---

## 为什么做 NN远程？

基于开源的 [moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) 与 [Sunshine](https://github.com/LizardByte/Sunshine)，原版客户端在 **iPad 远控 macOS** 场景下存在诸多痛点：纯英文界面、切后台易断连、Windows 键位工具条、触屏双指手势残缺、主副屏切换不便等。

**NN远程** 围绕 **iPad Pro / Air 远控 Mac + 管理飞牛 NAS** 进行了从视觉到交互的系统性重构，保持低延迟高画质串流的同时，让日常办公、写代码、多屏切换和 NAS 管理接近原生苹果生态体验。

---

## 视觉预览

### 主界面卡片（Mac mini + 飞牛 NAS）与 iOS 原生设置控件

> 采用 **Aluminum & Liquid Glass Pro Studio** 视觉语言，支持 **跟随系统 / 浅色 / 深色** 三态自适应切换；外部设置与远控内快捷抽屉完全统一，开关与滑条对齐原生 iOS 分组风格。

<div align="center">
  <img src="docs/images/showcase-ui.png" width="100%" alt="NN远程 主界面卡片与 iOS 控件深浅色预览" />
</div>

### 妙控风格立体悬浮 Mac 键盘 & 原生键盘 `1~0` 工具条

> 独立开发的 Mac 妙控风格悬浮全键盘，带 **3D 键帽立体阴影、按压下沉与放大气泡反馈、独立倒 T 方向键与可折叠双倍高 `↵` 小数字键盘**；保留原版 iPad 系统键盘方案，并在 `Esc / Tab` 顶栏加入 `1~0` 数字快捷键。

<div align="center">
  <img src="docs/images/showcase-keyboard.png" width="100%" alt="NN远程 妙控风格立体悬浮键盘与原生键盘工具条预览" />
</div>

---

## 核心特性

| 模块 | 亮点功能 |
| :--- | :--- |
| **直连与保活** | 全简体中文化；点主机卡片跳过二次应用列表直接进入远程桌面；切后台自动保活并在切回前台时无感重连；主界面支持 **下拉刷新** 实时重探主机状态 |
| **原生级触控手势** | **触摸屏模式**：单指轻点带涟漪反馈、0.45s 纯长按右键、双指/按住轻点锚定食指位置右键、双指平滑滚动、黑边非画面区防误触<br>**触控板模式**：双击接长按拖动、0.35s 短长按拖动、跨帧防丢鼠标唤醒 + 手动「找回鼠标」按钮<br>**全局手势**：三指左右滑直接切换 macOS 全屏应用空间（`⌃ + ←/→`） |
| **双键盘 + 防误触** | **妙控立体悬浮键盘**：可拖拽、缩放（`70%–130%`）、一键收起/展开小数字键盘、全区域触摸拦截防穿透桌面、按住预览松手确认（`⌫`/方向键长按连发）<br>**iPad 原生键盘**：顶部紧凑 Mac 工具条新增 `1~0` 数字键与 `⌃ ⌥ ⌘ ⇧` 修饰键联动；三指轻点呼出键盘默认关闭防误触（可在设置开启） |
| **内外统一设置** | 远控内提供可拖动悬浮球唤出侧边抽屉，与外部设置项完全同步：画质预设（流畅 720p / 高清 1080p / 原画全屏）、分辨率、帧率、码率、视频缩放、**被控端静音**（电脑不发声）、鼠标/滚动灵敏度实时调节 |
| **无交换切屏** | 支持在远控内一键切换 Mac 主屏 / 副屏，配合主机端 Sunshine 配置重载，**不互换 macOS 系统主副屏与程序坞位置**，自动轮询主机就绪并重连 |
| **飞牛 NAS Web 端** | 点击 `+ 添加` 原生兼容 **飞牛 NAS（fnOS）**，主界面独立硬件卡片呈现；内置桌面版全屏 WebView，持久化登录态，并使用 **iOS 系统钥匙串（Keychain）** 安全记住与自动填充账号密码 |

---

## 获取与编译

### 方式一：GitHub Actions 云端自动构建（推荐，无需本地 Xcode）

本仓库内置 [.github/workflows/build-ipa.yml](.github/workflows/build-ipa.yml)，推送代码或手动触发 `workflow_dispatch` 即可在云端自动打包未签名 `.ipa`：

1. 打开本仓库的 [**Actions**](https://github.com/jiakunlin123/nnremote/actions/workflows/build-ipa.yml) 页面；
2. 点击最新成功构建的记录，在底部 **Artifacts** 下载 `NNRemote-x.x.x-IPA`；
3. 解压得到 `NNRemote-x.x.x.ipa`，使用 **AltStore / SideStore / Sideloadly / 爱思助手** 等工具签名侧载至 iPad / iPhone。

### 方式二：本地 Xcode 编译

```bash
git clone --recursive https://github.com/jiakunlin123/nnremote.git
cd nnremote
python3 setup-deps.py
open Moonlight.xcodeproj
```

在 Xcode 中选择 `Moonlight` Target，于 **Signing & Capabilities** 修改为自己的 Team 与 Bundle Identifier 后直接编译运行到真机。

---

## 版本记录

- **v1.0.2 (Build 3)**：妙控风格 3D 立体悬浮键盘与按压气泡/震动反馈、全面防误触（防穿透 + 松手确认 + 默认关闭三指误弹）、原生键盘 `Esc/Tab` 栏新增 `1~0` 数字键、触摸屏黑边防误点、iOS 原生 `UISwitch` / `UISlider` 分组设置、主界面下拉刷新、飞牛 NAS Web 端（含 Keychain 记住密码）、副屏切换轮询重载防卡死。
- **v1.0.1 (Build 2)**：内外设置统一化、新增画质快捷预设与「被控端静音」、可收起小数字键盘、强化触控板防丢鼠标唤醒、切换显示器改为 Sunshine `output_name` 无交换方案。
- **v1.0.0 (Build 1)**：更名「NN远程」、全新 Theme B 硬件图标与 Theme A 亮/暗/跟随系统自适应 UI、悬浮 Mac 全键盘、远控内快捷抽屉、触控板双击接长按拖动、三指切换 macOS 全屏空间、原生级触摸屏手势与涟漪反馈。

---

## 开源致谢与许可

- 本项目基于 [moonlight-stream/moonlight-ios](https://github.com/moonlight-stream/moonlight-ios) 二次开发，原版英文说明留存于 [README.upstream.md](README.upstream.md)。
- 服务端推荐配合开源的 [LizardByte/Sunshine](https://github.com/LizardByte/Sunshine) 使用。
- 遵循上游 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE.txt) 开源协议。
