# MiPB InfoChecker 发布构建

应用版本取自 [pubspec.yaml](../apps/flutter/pubspec.yaml) 的 `version`。升级时同时递增 `+` 后的构建号。Rust 协议核心独立版本化。构建命令从仓库根目录执行，输出位于 `dist/`。

## macOS 通用版

安装 Xcode、Flutter 和两个 Rust 目标。开发验收使用本机临时签名。

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
scripts/release-macos.sh --local
```

正式构建使用钥匙串中的 Developer ID Application 证书。设置 `MIPB_NOTARY_PROFILE` 后，脚本会将 DMG 提交给 Apple 公证，等待结果并装订公证票据。省略此变量仅执行签名。

```bash
export MIPB_MAC_IDENTITY='Developer ID Application: 证书持有者 (团队 ID)'
export MIPB_NOTARY_PROFILE='MiPB'
scripts/release-macos.sh
```

脚本将双架构 Rust 库嵌入应用，依次签署框架、动态库、应用和 DMG。用 Finder 打开 DMG，拖入「应用程序」。从仓库外启动，确认显示协议版本且可连接设备。

## Windows x64

安装 PowerShell 7、Visual Studio 的「使用 C++ 的桌面开发」工作负载、Flutter 和 x64 MSVC Rust 工具链。

```powershell
pwsh scripts/release-windows.ps1
```

脚本打包整个 Flutter Release 目录。在未安装开发工具的 Windows x64 电脑上解压并启动。若提示缺少 MSVCP 或 VCRUNTIME，安装 [Microsoft Visual C++ x64 运行库](https://aka.ms/vs/17/release/vc_redist.x64.exe)。

## Windows 与 Linux 云端构建

在 GitHub Actions 中运行 [Windows and Linux release packages](../.github/workflows/desktop.yml)，使用 main 分支上的工作流，在 `tag` 填写已有的正式版标签。也可以通过 GitHub CLI 触发：

```bash
gh workflow run desktop.yml --ref main -f tag=v1.0.0
```

工作流检出指定标签，核对应用版本，分别在 Windows x64 和 Ubuntu 24.04 x86_64 上构建。测试会从仓库外启动应用，用演示快照打开概览和电芯页，并调用包内的 Rust 协议库检查版本与枚举接口。USB 真机通信按[验收清单](device-acceptance.md)另测。

两个任务成功后，将运行编号填入下面的命令。工作流只有读取仓库的权限，发布由有写入权限的维护者执行。

```bash
run_id=替换为运行编号
gh run download "$run_id" --pattern 'desktop-*' --dir dist --merge
gh release upload v1.0.0 dist/MiPB-InfoChecker-1.0.0-Windows-x64.zip dist/MiPB-InfoChecker-1.0.0-Linux-x64.tar.gz
```

发布 Linux 版时保留 tar.gz，以便解压后保留可执行权限和库目录。Linux 桌面依赖和 USB 授权见 [README](../README.md#windows-与-linux-使用说明)。

### Windows 安装向导

将 ZIP 上传至对应 Release 后运行 [Windows installer](../.github/workflows/windows-setup.yml)。工作流直接解压已发布的便携包，用 Inno Setup 构建中英文安装向导，在临时 Windows 环境中验证安装、快捷方式、演示启动和卸载。

```bash
gh workflow run windows-setup.yml --ref main -f tag=v1.0.0
```

从本次安装向导工作流取回 EXE，追加到同一版本。

```bash
run_id=替换为安装向导运行编号
gh run download "$run_id" --name windows-setup --dir dist
gh release upload v1.0.0 dist/MiPB-InfoChecker-1.0.0-Windows-x64-Setup.exe
```

## Android ARM64

准备 Android SDK、Build Tools、NDK、JDK、Flutter、cargo-ndk 及 `aarch64-linux-android`。可用 `ANDROID_HOME` 和 `ANDROID_NDK_HOME` 指定 SDK 与 NDK。

发布密钥仅首次创建。已有同名应用发布密钥时沿用原密钥。将密钥库保存在仓库外，密钥库与密码分别备份。参见 [Android 应用签名](https://developer.android.com/studio/publish/app-signing)。

```bash
mkdir -p "$HOME/.android"
keytool -genkeypair -keystore "$HOME/.android/mipb-release.p12" -storetype PKCS12 \
  -alias mipb -keyalg RSA -keysize 3072 -validity 10000
```

在本机创建 `apps/flutter/android/key.properties`。该文件已被 Git 忽略。填写实际绝对路径，PKCS12 默认使用同一密码。

```properties
storeFile=/绝对路径/mipb-release.p12
storePassword=密钥库密码
keyAlias=mipb
keyPassword=私钥密码
```

```bash
scripts/release-android.sh
```

脚本只构建 ARM64 APK，并检查签名和 Rust 库。Flutter 的分 ABI 构建会给 ARM64 版本号加 2000，后续更新应沿用此构建方式。测试签名与正式签名不同，不能直接覆盖安装。卸载应用会删除本地记录，请先保留所需数据。

## 发布范围

按[真机集成验收清单](device-acceptance.md)验证最终安装包。将[更新日志](../CHANGELOG.md)中对应版本标记为发布日期。预发布使用 `v1.0.0-rc.1` 形式的标签，标记为 Pre-release。正式版使用 `v1.0.0` 形式的标签。

发布附件仅包含验收通过的 DMG、Windows x64 安装程序与 ZIP、Linux x64 tar.gz 和 Android ARM64 APK。`-local` 文件仅供本机验收。
