> **目前仅在小米金沙江 5000 新版（WPB0525S，超薄磁吸 5000 27W）上得到充分验证。** 型号列表中的其他设备仍需实测。

## MiPB InfoChecker

通过 USB 读取充电宝电量、健康度、循环次数和各节电芯状态，查看电芯编码及历史异常。可以按设备保存读数、比较变化，也可以导出完整 JSON 或用于反馈的脱敏 JSON。

## 下载与安装

- **macOS 12 及以上**　下载 `macOS-universal.dmg`，支持 Apple Silicon 和 Intel。将应用拖入「应用程序」。已使用 Developer ID 签名，尚未公证，首次启动可能收到系统提示。
- **Android 7.0 及以上 ARM64**　下载 `Android-arm64.apk`，手机需支持 USB Host / OTG。已使用正式密钥签名。安装过测试签名版的用户请先保存所需数据，卸载旧版会清除本地记录。新版的 USB 授权、重连及主动退出仍待真机复验。
- **Windows x64**　推荐下载 `Windows-x64-Setup.exe`，支持简体中文和英文，默认只为当前用户安装。需要免安装版时下载 `Windows-x64.zip`，完整解压后运行 `mipb_infochecker.exe`。请保留 DLL 和 data 文件夹。应用未做 Windows 代码签名。
- **Linux x86_64**　下载 `Linux-x64.tar.gz`，解压后在目录内运行 `./mipb_infochecker`。基于 Ubuntu 24.04 构建，需要 GTK 3 和 libudev。遇到 USB 权限问题请查看 [Linux 使用说明](https://github.com/BeetMan/MiPB-Infochecker#windows-与-linux-使用说明)。

## 首次连接

用支持数据传输的 USB-C 线连接 WPB0525S 的 C1 口，**连续快速按 8 次充电宝按键**，再打开应用连接。普通断开保留数据模式。选择「让充电宝退出数据传输模式」后，下次使用需重新按键。

欢迎在 [Issues](https://github.com/BeetMan/MiPB-Infochecker/issues) 反馈其他型号的实测情况。请使用「更多 → 导出脱敏 JSON（反馈用）」，并遮盖截图中的序列号和电芯编码。
