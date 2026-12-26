# MiPB InfoChecker 发布构建

## 推送正式版标签

在准备发布的提交上创建并推送新的 `vX.Y.Z` 标签。以 1.1.0 为例，命令中的版本应换成尚未使用的新版本。

```bash
git tag v1.1.0
git push origin v1.1.0
```

[四平台发布工作流](../.github/workflows/release.yml)检出标签指向的代码，按标签设置应用版本。无需手动修改 `pubspec.yaml`、提前创建 Release 或逐个上传文件。版本号各段使用 0–999 的十进制整数，不加前导零。普通分支推送和 `v1.1.0-rc.1` 这样的预发布标签不会触发正式发布。

| 构建机 | 产物 | 构建检查 |
| --- | --- | --- |
| macOS | Universal DMG | 双架构、Developer ID 签名、挂载和协议库自检 |
| Android | ARM64 APK | 正式签名、协议库、包名、启动器名称和版本 |
| Windows x64 | ZIP、Setup.exe | 从 ZIP 启动演示，再用同一目录制作安装向导，验证安装、启动、快捷方式与卸载 |
| Linux x86_64 | tar.gz | 协议库自检、虚拟显示器下的演示启动 |

四个平台均成功后，发布任务收集五个附件，使用[发布说明](release-notes.md)及 GitHub 自动生成的变更记录创建正式版。发布前可更新说明中的型号验证范围和已知限制。构建失败时可在 Actions 中重跑失败的任务。已发布的版本需要修复时，使用更高版本的新标签。

Android 的基础版本号为 `X × 1000000 + Y × 1000 + Z`，Flutter 分 ABI 打包会再加 2000。其他平台使用工作流运行编号加 1 作为构建号。Rust 协议核心独立版本化。

## 试构建

在 [Actions](https://github.com/BeetMan/MiPB-Infochecker/actions/workflows/release.yml) 中选择 Run workflow，或运行：

```bash
gh workflow run release.yml --ref main -f version=1.1.0
```

手动运行使用相同的签名和构建流程，省略版本号时读取源码中的应用版本。试构建不创建标签或发布 Release，工作流产物保留 7 天。

在 Actions 运行页面下载 `desktop-preview-Windows` 和 `desktop-preview-Linux`，查看应用加载演示快照后截取的概览、电芯、调试台和支持型号页面。截图来自 Windows 安装版与 Linux 解压目录，和安装包分开保存。真机通信参见[验收清单](device-acceptance.md)。

## 签名凭据

在仓库 Settings → Secrets and variables → Actions 中维护以下 Repository secrets。密钥库均为 PKCS#12，Base64 使用单行编码。

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android 发布密钥库，别名 `mipb` |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库与私钥共用的密码 |
| `MACOS_P12_BASE64` | Developer ID Application 证书及其私钥 |
| `MACOS_P12_PASSWORD` | 导出证书时设置的密码 |

Android 升级须使用原发布密钥。macOS 在临时钥匙串中签名，云端构建后再[单独公证 DMG](#公证云端签名的-dmg)。Windows 安装向导支持简体中文和英文，程序和安装包均未做 Windows 代码签名。

### 公证云端签名的 DMG

在 Mac 上用 `xcrun notarytool store-credentials MiPB` 按提示把公证凭据保存到本机钥匙串。下载该版本已签名的 DMG，直接提交原文件。以 1.1.0 为例，在下载目录运行：

```bash
dmg=MiPB-InfoChecker-1.1.0-macOS-universal.dmg
xcrun notarytool submit "$dmg" --keychain-profile MiPB --wait
```

Apple 返回 `Accepted` 后，把公证票据装订到 DMG，并检查 Gatekeeper 的判定。

```bash
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
```

确认显示 `accepted` 和 `Notarized Developer ID` 后，用装订后的 DMG 更新同名 Release 附件。重新下载并验证票据，再更新发布说明。参见 [Apple 公证工作流](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。

## Microsoft Store 版

[商店打包流程](../.github/workflows/windows-store.yml)从指定正式版的 Windows x64 便携包生成 MSIX，再解包验证四个页面。工作流只接受手动触发，产物 `Microsoft-Store-x64` 保留 7 天，含 MSIX、四张截图和 300 × 300 图标。GitHub Release 的安装版和便携版保持原样。

在 Partner Center 的「应用和游戏」中为 MSIX 应用保留名称。按「产品管理 → 产品标识」页面填写仓库的 Actions 变量，保留发布者字段的 `CN=` 前缀。

| Actions 变量 | Partner Center 字段 |
| --- | --- |
| `MIPB_STORE_IDENTITY_NAME` | Package/Identity/Name |
| `MIPB_STORE_PUBLISHER` | Package/Identity/Publisher |
| `MIPB_STORE_PUBLISHER_DISPLAY_NAME` | Package/Properties/PublisherDisplayName |
| `MIPB_STORE_DISPLAY_NAME` | 保留的显示名称，默认 `MiPB InfoChecker` |

前三项全部留空时会生成 `-preview.msix`，仅供打包验证。填齐后生成 `-store.msix`。运行时指定 GitHub 正式版号，或省略版本号使用最新正式版。

```bash
gh workflow run windows-store.yml -f version=1.1.0
```

也可以在 Windows 上用 PowerShell 7.3 及以上版本和 Windows SDK 从本地 ZIP 打包。下例读取同名环境变量。

```powershell
$identity = @{
  IdentityName = $env:MIPB_STORE_IDENTITY_NAME
  Publisher = $env:MIPB_STORE_PUBLISHER
  PublisherDisplayName = $env:MIPB_STORE_PUBLISHER_DISPLAY_NAME
}
if ($env:MIPB_STORE_DISPLAY_NAME) { $identity.DisplayName = $env:MIPB_STORE_DISPLAY_NAME }
./scripts/package-windows-store.ps1 -Zip ./dist/MiPB-InfoChecker-1.1.0-Windows-x64.zip @identity
```

MSIX 版本取自主程序，第四段按商店要求设为 0。包中声明桌面版 Visual C++ 运行库依赖。应用以普通用户权限运行，使用 `runFullTrust` 启动 Win32 程序并加载 Rust 协议库访问 USB HID 设备。提交前核对产品标识、版本、[隐私声明](privacy-windows.md)和设备需求。只向 Partner Center 上传 `-store.msix`，审核通过后由微软签名。

## 本地构建

本地脚本读取 [pubspec.yaml](../apps/flutter/pubspec.yaml)，从仓库根目录执行，输出位于 `dist/`。本地构建如需覆盖云端安装包，应使用相同的签名并保持构建号递增。

### macOS 通用版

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

### Windows x64

安装 PowerShell 7、Visual Studio 的「使用 C++ 的桌面开发」工作负载、Flutter 和 x64 MSVC Rust 工具链。

```powershell
pwsh scripts/release-windows.ps1
```

脚本打包整个 Flutter Release 目录。在未安装开发工具的 Windows x64 电脑上解压并启动。若提示缺少 MSVCP 或 VCRUNTIME，安装 [Microsoft Visual C++ x64 运行库](https://aka.ms/vs/17/release/vc_redist.x64.exe)。

### Android ARM64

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
