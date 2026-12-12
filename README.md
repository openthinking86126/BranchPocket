<p align="center"><img src="mac/BranchPocketMac/Assets.xcassets/AppIcon.appiconset/icon_128.png" width="100" alt="BranchPocket"></p>
<h1 align="center">BranchPocket</h1>
<p align="center"><strong>在手机上，查看 Mac 上还没提交的代码。</strong><br>Review your Mac’s uncommitted Git changes from your phone.</p>
<p align="center"><a href="#quick-start">English</a> · <a href="https://github.com/openthinking86126/BranchPocket/releases">Mac 下载</a> · <a href="PRIVACY.md">数据与权限</a> · <a href="LICENSE">MIT</a></p>

让编码助手改一下按钮，离开书桌后才想起来问一句，登录逻辑也被改了吗？即使远程仓库还没有新提交，打开 BranchPocket 就能从手机检查 Mac 上的工作区。

<p align="center">
<img src="docs/images/home.png" width="31%" alt="待提交和待推送的仓库">
<img src="docs/images/repository.png" width="31%" alt="PaperGarden 的两个改动文件">
<img src="docs/images/diff.png" width="31%" alt="LoginView.swift 的逐行差异">
</p>
<p align="center"><sub>iOS 模拟器实拍 · 演示数据 · 默认只读</sub></p>

## 可以做什么

- 在首页找出改过文件、还有提交待推送的仓库。按目录、来源或自定义分组浏览，支持嵌套仓库和 worktree。
- 查看已跟踪文件的差异、暂存区、最近提交和分支。未跟踪文件只列名称，暂存后可查看内容。
- 在 Mac 上单独给某台设备授权后，可以逐文件暂存、取消暂存、提交、管理分支、获取远程更新、快进拉取和推送。提交和推送分开执行。
- 可选的 DeepSeek 助手支持解释改动、草拟提交说明和提出 Git 操作计划。每次发送前都需要在 Mac 确认。iOS 另有改动概览和可选 APNs 提醒。

## 第一次连接

**Mac 与手机需要在同一可信局域网，Mac 保持唤醒。** 仓库浏览无需托管平台账号。当前手机端提供源码，需要自行构建。界面以简体中文为主。

1. 在 macOS 14 或以上安装 Xcode Command Line Tools，确保系统 Python 3、Git、OpenSSL 可用。从 [Releases](https://github.com/openthinking86126/BranchPocket/releases) 下载 Mac ZIP，或运行下方脚本自行构建。解压后将 App 移入应用程序目录。
2. 在菜单栏点击 BranchPocket，选择一个只含测试仓库的文件夹。确认后开始共享目录内的 Git 仓库。首次安装不会预选目录或开启登录自启。
3. 打开手机端，允许本地网络访问。在 Mac 点“配对新设备”，手机选择这台 Mac，输入六位码。找不到时可手动输入局域网主机名或 IP，默认端口 8876。
4. 新设备默认只读。需要修改仓库或共享分组时，在 Mac 对应设备下开启写入，并在手机刷新。授权涵盖所有共享仓库。移除设备可撤销后续访问，退出 Mac 应用停止服务。

**Mac 下载说明**　ZIP 包含 arm64 和 x86_64。应用使用 ad hoc 本地签名，未使用 Developer ID，未经 Apple 公证。系统可能阻止首次打开。可优先从源码构建，下载校验见下方。不要关闭系统安全保护。

~~~sh
# 在下载目录核对 ZIP 和随附的校验文件
shasum -a 256 -c BranchPocket-Mac.zip.sha256
~~~

## 从源码构建

~~~sh
git clone https://github.com/openthinking86126/BranchPocket.git
cd BranchPocket
# 已包含 Xcode 工程，需安装完整 Xcode
./scripts/build-mac.sh
# 输出 build/BranchPocket-Mac.zip 和同名 .sha256 文件

# 在 iOS 模拟器编译，不需要开发者账号
xcodebuild -project BranchPocket.xcodeproj -scheme BranchPocket \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# Android 8.0+，JDK 17、Android SDK 35，先配置 ANDROID_HOME
(cd android && ./gradlew :app:assembleDebug)
~~~

**iOS 17+ 真机**　复制 Config/Secrets.example.xcconfig 为 Config/Secrets.xcconfig。为自己的签名团队设置 DEVELOPMENT_TEAM 和唯一的 PHONE_BUNDLE_ID，配置主应用及 Widget 共用的 App Group，并为主应用配置 Push Notifications 能力。真机需要相应签名权限。应用标识、共享组和 APNs topic 使用同一配置来源。请勿提交个人配置。

**Android**　用 Android Studio 打开 android 目录，选择 JDK 17，运行 app；命令行构建产物位于 android/app/build/outputs/apk/debug/。不需要内测分发服务。

## Quick start

BranchPocket pairs an iPhone, iPad or Android phone with a menu bar app on your Mac. It reads the actual working tree, including changes that have never reached a Git hosting service. The UI is primarily in Simplified Chinese.

1. Use macOS 14+ with Git, OpenSSL and Python 3 available via Command Line Tools. Build with the script above or download the universal Mac ZIP. The app is ad hoc signed and not notarized. macOS may block the downloaded app.
2. Select a trusted test folder. Build the iOS 17+ client in Xcode or the Android 8+ client with JDK 17 and SDK 35. Mobile binaries are not included.
3. On a trusted LAN, select your Mac and enter its one-time code. Access starts read-only. Enable writes per device on the Mac to stage, commit or push. Your Mac must stay awake.
4. Remote Git operations use the Mac’s credentials and hooks. Optional AI requests require review on the Mac before data goes to DeepSeek. Never expose the server to the public internet.

## 开发与安全

[架构与协议](docs/architecture.md) · [行为矩阵](docs/verification.md) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [隐私说明](PRIVACY.md) · [更新记录](CHANGELOG.md)

通过 MIT 许可证分发。第三方组件保留各自的许可证，见 [NOTICE](NOTICE.md)。
