## 本次更新

- **概览与电芯**　重新排布电量、健康度、循环和电芯读数。手机可以在概览展开设备资料。宽屏可并排查看设备和电池组信息。
- **滚动与切页**　改善 Android 连续拖动时的跟手性。点按或横拖底栏时，原页会停在离开的位置。修复展开读取记录、编码详情时列表自行滚动的问题。
- **桌面窗口**　连接状态和读数同步更新。缩小窗口或放大字号时，顶栏保留完整的状态信息，型号查询会按可用宽度切换表格或列表。

[查看手机和桌面截图](https://github.com/BeetMan/MiPB-Infochecker#界面预览) · [安装说明](https://github.com/BeetMan/MiPB-Infochecker#下载与安装) · [反馈问题](https://github.com/BeetMan/MiPB-Infochecker/issues)

## 选择下载文件

| 平台 | 附件名后缀 | 安装说明 |
| --- | --- | --- |
| Android 7.0+ ARM64 | `Android-arm64.apk` | 使用发布密钥签名。手机需支持 USB Host / OTG |
| Windows x64 | `Windows-x64-Setup.exe` | 中英文安装向导，默认仅为当前用户安装 |
| Windows x64 便携版 | `Windows-x64.zip` | 完整解压，运行 `mipb_infochecker.exe` |
| macOS 12+ | `macOS-universal.dmg` | 支持 Apple Silicon 和 Intel，拖入「应用程序」 |
| Linux x86_64 | `Linux-x64.tar.gz` | 解压后运行 `./mipb_infochecker`。需要 GTK 3 和 libudev |

## 连接与兼容性

已充分实测 **小米金沙江充电宝 超薄磁吸 5000 27W（WPB0525S）**。用数据线接 C1 口，快速连按充电宝按键 8 次，再在应用中连接。其他型号请先查询「支持型号」中的指定接口，兼容性仍待实测。

Android 版的包名和发布签名已在 Google Play 管理中心完成[站外分发注册](https://support.google.com/googleplay/android-developer/answer/16761053?hl=zh-Hans)。从 GitHub 安装 APK 时仍可能看到来源授权或扫描提示。更新时建议直接覆盖安装同签名版本，卸载会清除本地记录。

macOS 版已使用 Developer ID 签名并通过 Apple 公证，DMG 内附公证票据。Windows 版未做代码签名。

反馈问题时请使用「更多 → 导出脱敏 JSON（反馈用）」，并遮盖截图里的序列号和电芯编码。
