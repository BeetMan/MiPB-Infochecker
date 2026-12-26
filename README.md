<p align="center">
  <img src="apps/flutter/assets/icon.png" width="88" alt="MiPB InfoChecker 图标">
</p>
<h1 align="center">MiPB InfoChecker</h1>
<p align="center">用一根 USB 线，查看小米充电宝的电池健康度、循环次数和每颗电芯的状态。</p>
<p align="center">
  <a href="https://github.com/BeetMan/MiPB-Infochecker/releases/latest"><strong>下载最新版</strong></a> ·
  <a href="#首次连接">首次连接</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="https://github.com/BeetMan/MiPB-Infochecker/issues">反馈问题</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/ui-desktop-dark.png">
  <img src="docs/screenshots/ui-desktop.png" width="100%" alt="MiPB 桌面概览，左侧显示充电宝信息，右侧显示健康度、电压、电流、温度和循环次数">
</picture>

MiPB 是独立开发的非官方工具。电脑或 Android 手机可以通过 USB 直连充电宝，离线读取数据。保存几次读数后，就能在本机比较同一台设备的电量、温度和循环次数变化。

> **已充分实测的型号为 WPB0525S**（小米金沙江充电宝 超薄磁吸 5000 27W）。应用可查询 14 款型号的接口要求，其他型号的读取兼容性仍待实测。[查看各平台的验证范围](docs/device-acceptance.md#验证范围)

## 下载与安装

| 平台 | [v1.1.0 安装包](https://github.com/BeetMan/MiPB-Infochecker/releases/tag/v1.1.0) | 安装方法 |
| --- | --- | --- |
| Android 7.0+ · ARM64 | [APK](https://github.com/BeetMan/MiPB-Infochecker/releases/download/v1.1.0/MiPB-InfoChecker-1.1.0-Android-arm64.apk) | 手机需支持 USB Host / OTG，连接时允许 MiPB 访问 USB 设备 |
| Windows x64 | [安装版 EXE](https://github.com/BeetMan/MiPB-Infochecker/releases/download/v1.1.0/MiPB-InfoChecker-1.1.0-Windows-x64-Setup.exe) · [便携版 ZIP](https://github.com/BeetMan/MiPB-Infochecker/releases/download/v1.1.0/MiPB-InfoChecker-1.1.0-Windows-x64.zip) | 安装版有中英文向导。便携版完整解压后运行 `mipb_infochecker.exe` |
| macOS 12+ · Apple Silicon / Intel | [通用 DMG](https://github.com/BeetMan/MiPB-Infochecker/releases/download/v1.1.0/MiPB-InfoChecker-1.1.0-macOS-universal.dmg) | 打开磁盘映像，将应用拖入「应用程序」 |
| Linux x86_64 | [tar.gz](https://github.com/BeetMan/MiPB-Infochecker/releases/download/v1.1.0/MiPB-InfoChecker-1.1.0-Linux-x64.tar.gz) | 解压后在目录中运行 `./mipb_infochecker`，保留 `lib` 和 `data` |

Android 版的包名和发布签名已在 Google Play 管理中心完成[站外分发注册](https://support.google.com/googleplay/android-developer/answer/16761053?hl=zh-Hans)。APK 通过 GitHub 分发，安装时系统仍可能要求确认安装来源或提示进行 [Play Protect 扫描](https://developers.google.com/android/play-protect/warning-dev-guidance)。

macOS 版已使用 Developer ID 签名并通过 Apple 公证，DMG 内附公证票据。Windows 版未签名。

### Windows 与 Linux 使用说明

<details>
<summary>Windows 提示缺少 DLL，或 Linux 能识别设备但无法连接</summary>

**Windows**　便携版需保留同目录下的 DLL 和 `data`。如果提示缺少 MSVCP 或 VCRUNTIME，安装 [Microsoft Visual C++ x64 运行库](https://aka.ms/vs/17/release/vc_redist.x64.exe)。

**Linux**　发布包基于 Ubuntu 24.04 构建，依赖 GTK 3 和 libudev。导出 JSON 需要桌面文件选择器。如果 USB 已能识别设备，但应用提示权限不足，可在使用 systemd-logind 的本机桌面上为 WPB0525S 添加 [hidraw 访问规则](https://github.com/libusb/hidapi/blob/master/udev/69-hid.rules)。

以下规则只匹配 USB ID 为 `2717:5116` 的设备。执行后重新插拔充电宝。

```bash
echo 'KERNEL=="hidraw*", ATTRS{idVendor}=="2717", ATTRS{idProduct}=="5116", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/69-mipb-wpb0525s.rules
sudo udevadm control --reload-rules
```

</details>

## 首次连接

1. **找对接口。** 在手机上打开「更多 → 支持的型号」，或在电脑侧栏选择「支持型号」。按机身型号搜索，WPB0525S 接 **C1**，WPB1007ZX 接 **C2**。
2. **进入数据传输模式。** 用能传数据的 USB-C 线连接充电宝和电脑或手机，快速连按充电宝按键 **8 次**。如果已经检测到设备，直接连接即可。
3. **读取数据。** 在「概览」中选择设备并点「连接」。Android 弹出 USB 授权提示时选择允许。连接成功后，MiPB 会自动读取电池组和电芯信息。

## 界面预览

在手机上，点按或横拖底栏、左右滑动页面都可以切换页签。切回来时，列表会停在离开的位置。桌面窗口足够宽时，概览会并排显示设备信息和电池状态。

<p align="center">
  <img src="docs/screenshots/ui-phone-overview.png" width="32%" alt="手机概览，查看电量和电池状态">
  <img src="docs/screenshots/ui-phone-cells.png" width="32%" alt="深色模式下的分电芯读数和电芯编码解析">
  <img src="docs/screenshots/ui-phone-records.png" width="32%" alt="我的充电宝，展开一条记录查看与上一次的变化">
</p>
<p align="center"><sub>概览 · 电芯 · 读取记录　｜　界面使用脱敏快照和模拟记录展示</sub></p>

<details>
<summary>查看 Windows 型号查询和 Linux 电芯详情</summary>

**Windows · 支持型号**　用机身型号查找指定接口。当前读取的型号会在表格中高亮。

![Windows 的型号表显示接口、温度范围及 Qi2 支持情况](docs/screenshots/ui-windows-models.png)

**Linux · 电芯**　上方是各颗电芯的读数，下方是原始编码和解析结果。

![Linux 上的分电芯状态和编码详情](docs/screenshots/ui-linux-cells.png)

</details>

## 读数与记录

| 想了解什么 | 在哪里看 |
| --- | --- |
| 充电时的功率、温度和电流 | 在手机「电池状态」或桌面顶栏打开「实时刷新」。在「更多 → 刷新间隔」选择 2、5、10 或 30 秒 |
| 电芯生产日期、组装厂和型号 | 打开「电芯」，查看各颗电芯的温度、电压、电流和编码解析。部分字段取决于设备返回的数据 |
| 和上次相比有什么变化 | 点「保存本次记录」，在「读取记录」或「我的充电宝」里展开对比。每台设备按序列号归档，最多保留 300 条 |
| 设备报告过哪些异常 | 查看「概览 → 异常记录」。有异常时卡片会置顶，读取中断时保留已读部分并提示原因 |

## 常见问题

**扫描不到充电宝怎么办？** 确认线缆支持数据传输、接口正确，并关闭正在占用设备的网页或应用。部分 Android 手机需要在系统设置中开启 OTG。进入数据传输模式后再点「重新扫描」。

**断开后为什么能直接重连？** 「断开」只释放本次连接。要让充电宝退出数据传输模式，请在「更多」里选择对应命令。下次连接前需要重新连按 8 次。

**iPhone 或 iPad 能用吗？** 目前没有 iOS 或 iPadOS 直连版。可以把充电宝接到电脑上，通过[局域网桥接](docs/cli.md#桥接服务)在手机浏览器中查看。

**异常记录为零代表什么？** 表示这次没有读到历史异常。该数字不能单独用来判断当前电芯是否正常。

**标称功率和屏幕读数为什么不同？** 概览功率由本次读取的电压和有符号电流相乘得到，会随充放电状态变化。部分型号在原始数据中的中英文标称瓦数也有差异，详见[型号数据说明](docs/protocol.md#型号与电芯编码)。

## 隐私与反馈

保存的记录存放在本机。卸载 Android 应用会清除本地记录，更新前请留好需要的数据。Windows 用户可查阅[隐私声明](docs/privacy-windows.md)，了解设备信息、归档和导出的处理方式。

在 [Issues](https://github.com/BeetMan/MiPB-Infochecker/issues) 反馈时，请附应用版本、系统、机身型号、使用的接口和复现步骤。可以通过「更多 → 导出脱敏 JSON（反馈用）」附上读数。脱敏导出会移除序列号、握手扩展、原始响应帧和电芯编码。请另行遮盖截图中的设备编号，完整 JSON 和调试报文可能含有这些信息。

## 从源码构建

桌面和 Android 共用 Flutter 界面与 Rust 协议核心。没有充电宝也能用仓库内的示例快照运行。

- [Flutter 开发、离线演示与测试](apps/flutter/README.md) · [四平台打包与签名](docs/release.md)
- [USB 协议与 Rust FFI](docs/protocol.md) · [命令行、Web 与局域网桥接](docs/cli.md)
- [真机验收清单](docs/device-acceptance.md) · [更新日志](CHANGELOG.md)

## 数据来源与许可

[型号库](apps/flutter/assets/data/models.json)和[电芯编码字典](apps/flutter/assets/data/battery_code_maps.json)来自[小米充电宝详情查询](https://powerbank.mieco.net/)。项目自有代码采用 [MIT 许可](LICENSE)。界面使用 [MiSans](apps/flutter/assets/licenses/MiSans-LICENSE.txt) 和社区组件库 [flutter_miuix](https://pub.dev/packages/flutter_miuix)（[Apache-2.0](https://pub.dev/packages/flutter_miuix/license)）。第三方资源的权利归各自权利人所有，应用内可从「更多 → 关于 → 字体与开源许可」查看许可全文。
