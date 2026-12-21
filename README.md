<p align="center"><img src="apps/flutter/assets/icon.png" width="92" alt="MiPB InfoChecker"></p>

# MiPB InfoChecker

通过 USB 读取小米充电宝的电量、健康度、循环次数、电芯状态和历史异常。可以在本机按设备保存读数，比较前后变化。

本项目独立开发，非小米官方应用。小米提供的网页版见 [小米充电宝详情查询](https://powerbank.mieco.net/)。

[下载安装包](https://github.com/BeetMan/MiPB-Infochecker/releases) · [更新日志](CHANGELOG.md) · [反馈问题](https://github.com/BeetMan/MiPB-Infochecker/issues) · [从源码构建](#从源码构建)

## 安装

> **验证范围**　目前仅在小米金沙江 5000 新版（WPB0525S，超薄磁吸 5000 27W）上得到充分验证。其他型号的兼容性有待实测。

[最新正式版](https://github.com/BeetMan/MiPB-Infochecker/releases/latest) 提供 macOS、Android、Windows x64 和 Linux x64 下载。

| 平台 | 文件 | 安装方式 |
| --- | --- | --- |
| macOS 12 及以上 | macOS-universal.dmg | 支持 Apple Silicon 和 Intel。打开后拖入「应用程序」 |
| Android ARM64 | Android-arm64.apk | 在支持 USB Host / OTG 的手机上安装，按系统提示允许 USB 访问 |
| Windows x64 安装版 | Windows-x64-Setup.exe | 运行中英文安装向导，默认仅为当前用户安装，可选桌面快捷方式 |
| Windows x64 便携版 | Windows-x64.zip | 完整解压，保留 DLL 和 data 目录，运行 `mipb_infochecker.exe` |
| Linux x86_64 | Linux-x64.tar.gz | 解压后在桌面会话中运行 `./mipb_infochecker`，保留 lib 和 data 目录 |

### Windows 与 Linux 使用说明

Windows 安装版和便携版任选其一。安装版可从系统「已安装的应用」中卸载。两个版本均未进行 Windows 代码签名。若系统提示缺少 VCRUNTIME 或 MSVCP，安装 [Microsoft Visual C++ x64 运行库](https://aka.ms/vs/17/release/vc_redist.x64.exe)。

Linux 包基于 Ubuntu 24.04 x86_64 构建，依赖 GTK 3 和 libudev。导出 JSON 需要桌面环境提供 XDG 文件选择器。以 1.0.0 为例，下载后在文件所在目录执行：

```bash
tar -xzf MiPB-InfoChecker-1.0.0-Linux-x64.tar.gz
cd MiPB-InfoChecker-1.0.0-Linux-x64
./mipb_infochecker
```

如果 Linux 可以识别充电宝但打开设备时提示权限不足，可为 WPB0525S 设置 [hidraw 访问规则](https://github.com/libusb/hidapi/blob/master/udev/69-hid.rules)。下面的规则仅匹配 USB ID 为 `2717:5116` 的设备，适用于使用 systemd-logind 的本机桌面会话。

```bash
echo 'KERNEL=="hidraw*", ATTRS{idVendor}=="2717", ATTRS{idProduct}=="5116", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/69-mipb-wpb0525s.rules
sudo udevadm control --reload-rules
```

重新插拔后再连接。其他型号请先核对 USB ID。

## 连接充电宝

1. 查看「支持型号」中的指定接口。手机从右上角「更多」进入，桌面从侧栏进入。
2. 用支持数据传输的 USB-C 线连接电脑或手机。WPB0525S 使用 C1 口。
3. **连续快速按 8 次充电宝按键**进入数据传输模式，然后在应用里选择设备并连接。

型号列表共 14 款，包括 WPB0525S、WPB1007ZX、WPB1025S 等。完整列表和接口要求见[型号数据](apps/flutter/assets/data/models.json)中 `isShow` 为真的条目。各平台进度见[平台支持](#平台支持)。

## 界面预览

桌面端深色主题及手机布局，使用脱敏演示快照。

![桌面端概览](docs/screenshots/v1-desktop.png)

<p align="center">
  <img src="docs/screenshots/v1-phone-overview.png" width="36%" alt="手机概览">
  <img src="docs/screenshots/v1-phone-cells.png" width="36%" alt="手机电芯详情">
</p>

## 常见问题

**找不到设备？** 检查线材、指定接口和数据传输模式。Android 部分机型需在系统设置开启 OTG。请关闭正在占用设备的其他应用或网页，再重新扫描。

**断开后为什么还能连接？** 普通断开只释放当前连接。要退出数据模式，选择「更多 → 让充电宝退出数据传输模式」。之后再次读取需重新连按 8 次。

**没有异常记录就代表电芯正常吗？** 零条记录只表示没有读到对应的历史异常。读取不完整时，界面会提示失败原因及已保留的记录数。

## 隐私与反馈

Flutter 应用将保存的记录保存在本机，按设备 SN 归档。完整 JSON、剪贴板内容及调试报文可能包含序列号和电芯编码。

提交问题时，优先使用「更多 → 导出脱敏 JSON（反馈用）」。脱敏文件保留型号、采集时间、读数和历史异常，移除 SN、握手扩展、原始响应帧和电芯编码。分享前请检查文件和截图。完整备份请使用「导出完整 JSON」。

版本、协议核心和字体许可见「更多 → 关于」。发布维护见[打包说明](docs/release.md)和[真机验收清单](docs/device-acceptance.md)。

## 目录结构

```
crates/mipb-core    Rust 协议核心（CRC8 / 帧编解码 / 全部解码器 / 型号库 / 电芯编码字典 / 传输无关的客户端）
crates/mipb-ffi     C ABI 封装（hidapi 传输 + 宿主回调传输），供 Flutter / 原生宿主调用
apps/flutter        Flutter GUI（macOS / Windows / Linux / Android），手写 Dart FFI 绑定
packages/protocol   纯 TypeScript、零依赖的协议核心（Rust 移植的规范来源，保留未删）
apps/cli            node-hid 跨平台命令行 + 无依赖 HTTP/SSE 本地桥接服务
apps/web            Vite + React 18 + 纯 CSS 的 Web/PWA（WebHID 直连 与 桥接 双通道）
apps/desktop        Electron 桌面壳（早期方案，已被 Flutter 取代，保留备查）
tools/              官网数据提取脚本（型号库、电芯编码字典）与真机探针脚本
```

分层的目的：协议逻辑只写一份。Rust 核心是**唯一权威实现**（Flutter GUI 与未来原生 App 都走它），TS 版本作为协议规范与 golden 测试向量保留。

---

## 从源码构建

### Rust 核心 + Flutter GUI（主线）

```bash
# 1) 构建 Rust FFI 动态库（macOS: target/release/libmipb_ffi.dylib）
cargo build --release -p mipb-ffi

# 2) 跑 Rust 测试（协议 golden 向量 + 回环假设备 + FFI 会话）
cargo test

# 3) 真机冒烟（不发送断开命令，设备保持数据传输模式）
cargo run -q -p mipb-ffi --example probe

# 4) 启动 Flutter 桌面 GUI
cd apps/flutter && flutter run -d macos
```

也可以一步到位：`scripts/dev-macos.sh`（构建 Rust → 构建 Flutter → 启动 App）。

Windows x64 桌面（PowerShell 7 + Flutter 3.50.3 / Dart 3.14.3 已验证构建）用同目录下的一键脚本，它会构建 Rust → 构建 Flutter Windows → 启动 App；CMake 会把 `mipb_ffi.dll` 自动放到 exe 旁：

```powershell
pwsh scripts/dev-windows.ps1                 # debug 构建并启动
pwsh scripts/dev-windows.ps1 -Release        # release 构建并启动
pwsh scripts/dev-windows.ps1 -NoRun          # 只构建
# 无设备时用真机快照进入演示模式（只读、不发送命令）
pwsh scripts/dev-windows.ps1 -DemoFixture apps/flutter/test/fixtures/readall.json
```

Windows 按顺序查找 `mipb_ffi.dll`，依次为 `MIPB_LIB_DIR`、exe 所在目录、exe 旁的 `lib` 子目录、系统默认搜索路径，以及从 exe 所在目录向上 12 层内的 `target/{release,debug}`。手动构建前需在仓库根目录执行 `cargo build --release -p mipb-ffi`。一键脚本已包含这一步。

macOS 和 Linux 也支持 `MIPB_LIB_DIR`、系统默认搜索路径及仓库内的 `target/{release,debug}`。macOS 还会查找 App 包内的 `Contents/Frameworks`。

### TypeScript 旧栈（保留）

```bash
npm install          # 安装依赖（node-hid 在 macOS 上无需额外授权）
npm test             # 协议与桥接测试
npm run typecheck    # 三个子项目类型检查
npm run build        # 构建 Web 界面到 apps/web/dist
```

### 设备准备

1. 用**支持数据传输**的 USB-C 线，把充电宝的「指定 USB-C 口」接到电脑或手机（各型号指定口不同，Web 界面「支持的设备型号」里有表格，例如 WPB0525S 用 C1）。
2. **连续快速按 8 次**充电宝上的按键，进入数据传输模式（此时系统会枚举出 HID 设备 `XiaomiPowerBank`）。
3. 之后即可用 CLI 或 Web 界面连接。

> 会话结束时默认会发送「断开」命令，让设备退出数据传输模式；加 `--no-disconnect` 可让设备保持该模式，方便接着用官网或再次连接。

### 命令行

```bash
npm run cli -- devices                     # 列出本机 HID 设备（★ 标记疑似小米充电宝）
npm run cli -- info                        # 读取全部信息
npm run cli -- info --json --out snap.json # 输出/保存 JSON
npm run cli -- watch --interval 2000       # 持续刷新电池状态
npm run cli -- raw "A5 01 00 9D"           # 发送原始帧并打印响应
npm run cli -- record --out traffic.jsonl  # 录制全部收发报文
npm run cli -- decode "A5 11 12 00 ..."    # 离线解析报文（无需设备）
npm run cli -- models                      # 列出支持的型号
npm run cli -- serve --port 8765           # 启动本地桥接服务 + Web 界面
```

通用参数：`--no-disconnect`、`--verbose`（打印收发报文）、`--path <HID 路径>`、`--pid <产品 ID>`。

### Web 界面

两种连接方式：

- **WebHID 直连**：桌面 Chromium / Android Chrome，点击「建立连接」后在系统弹窗里选 `XiaomiPowerBank`。
- **本机桥接**：电脑上运行 `npm run cli -- serve`，同一台电脑的浏览器（含 Safari、Firefox）打开 `http://127.0.0.1:8765`。手机或其他电脑请按[桥接服务](#桥接服务)中的局域网示例连接。

界面包含：详细信息、分电池信息（含电芯编码解析）、异常记录、调试台（预设命令 / 自定义帧 / 报文日志），以及刷新、实时刷新、导出 JSON、断开连接。

开发模式：`npm run web`（Vite dev server）。

---

## 协议要点（已在真机验证）

帧格式：`0xA5 | cmd | len | payload | CRC8`
CRC-8：多项式 `0x07`、初值 `0`、MSB-first。主机输出报告固定 32 字节补零（reportId 0），设备输入报告 64 字节。

| 请求 | 响应 | 内容 |
| --- | --- | --- |
| `0x00` | `0x10` | 握手：型号 ID(2B LE) + SN(20B) + 充电状态 + 尾部 extra |
| `0x01` | `0x11` | 电池组信息（18B）：电量、健康度、循环、温度、电压、电流、故障码等 |
| `0x02` | `0x12` | 分电芯状态，每条 5B：温度 int8 / 电压 u16 / 电流 i16 |
| `0x03` | `0x13` | 历史异常记录，每条 8B：时间戳 u32 + 电芯号 + 状态字节 + 数值 u16 |
| `0x04` | `0x14` | 电芯编码：状态 + 序号 + ASCII |
| `0x05` | — | 断开（设备退出数据传输模式） |
| `0x08` | `0x18` | 电芯温度阈值与型号（官方仅在型号 ID > 14 时查询） |
| `0x0A` | — | 心跳（实测无响应） |

握手帧：`A5 00 0D | 时间戳(4B LE，固定 +28800) | "xiaomi-pb"(9B) | CRC8`。**请求命令字节必须是 `0x00`**（常量表里的 `0x10` 是响应命令，用错设备完全不回包）。

官方行为对照：每 15 秒 Hello 保活；请求 3 次重试 + 指数退避（500ms 起）；超时分别为电池信息 1s、电芯状态 8s、电芯编码 5s、温度阈值 5s、历史批次 2s、握手 1s；历史记录每批 7 条。

识别到的厂商 ID：`0x2717`（小米）、`0x1A86`（沁恒 CH340）。

---

## 桥接服务

`mipb serve` 会同时提供 Web 静态页面与以下接口：

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/status` | 设备与连接状态 |
| GET | `/api/events` | SSE 实时事件：`status` / `report` / `tx` |
| POST | `/api/write` | 发送原始帧，body `{"hex":"A5 01 00 9D"}`。不足 32 字节会补零，超过 32 字节拒绝 |

鉴权：`--token <密钥>`，请求需带 `x-mipb-token` 头或 `?token=`；监听非本机地址（`--host 0.0.0.0` 等）时**强制**要求 token。

手机或其他电脑访问时，不要用 `127.0.0.1`，改用运行桥接的电脑局域网地址，并带上实际端口与编码后的 token，例如：

```bash
npm run cli -- serve --host 0.0.0.0 --port 9011 --token 'a+b&c'
# 手机浏览器打开：http://192.168.1.8:9011?token=a%2Bb%26c
```

页面由桥接服务托管时，默认连当前来源；`npm run web` 开发服务器仍默认 `http://127.0.0.1:8765`。

---

## Rust 核心与 FFI

`crates/mipb-core` 与 TS 版本逐字段对齐（serde camelCase），测试直接复用 TS 的真机 golden 向量：

| 模块 | 内容 |
| --- | --- |
| `frame.rs` | CRC8、帧构造/解析、`strip_report_id`、`unix_to_iso8601` |
| `decoders.rs` | 握手 / 电池组 / 分电芯 / 电芯编码 / 历史异常 / 温度阈值 |
| `client.rs` | 传输无关的会话：握手、超时重试、历史分批去重、`readAll`、保活、断开 |
| `data.rs` | 型号库与电芯编码字典（`include_str!` 共享 JSON，与 Flutter 资源同源） |
| `battery_code.rs` / `faults.rs` | 电芯编码解析、故障码文案 |

`crates/mipb-ffi` 暴露 C ABI，**所有函数返回 JSON 字符串**（用 `mipb_free_string` 释放）；成功 `{"ok":true,"data":...}`，失败 `{"ok":false,"error":...,"aborted":bool}`。

| 函数 | 说明 |
| --- | --- |
| `mipb_version` | 核心版本 |
| `mipb_list_devices` | 枚举本机 HID 设备（筛选小米/沁恒，排除键盘鼠标） |
| `mipb_open(path\|NULL)` | 用 hidapi 打开设备（`NULL` = 自动挑第一个） |
| `mipb_open_external(write,read,close,ctx)` | 用宿主回调打开（iOS 桥接等可同步返回数据的场景） |
| `mipb_open_push(name,vid,pid)` | **推送式会话**（推荐移动端）：宿主喂报告、取待发帧 |
| `mipb_feed_report(handle,hex)` | 宿主送入一个输入报告 |
| `mipb_take_outbound(handle,max)` | 取走待发送的帧（已补零 32 字节） |
| `mipb_fail_transport(handle,msg)` | 宿主侧出错（拔出 / 读写失败），触发断开事件 |
| `mipb_call(handle,method,args)` | 会话方法，见下 |
| `mipb_drain_events(handle,max)` | 批量取事件（`frame` / `log` / `disconnect`） |
| `mipb_close(handle,send_disconnect)` | 关闭会话。桌面直连可用 `send_disconnect=true` 发送 0x05；推送式会话必须先停保活、发送 0x05、等宿主写完，再 `close(false)`。推送式直接 `close(true)` 会返回可恢复错误并保留句柄 |
| `mipb_free_string` | 释放返回的字符串 |

会话方法：`hello` `battery` `cells` `cellId` `tempModel` `history` `readAll` `sendRaw` `buildFrame` `sendCommand` `request` `keepalive` `abort` `status` `models`。

句柄是**进程级全局**，可安全地在后台 Isolate 里调用（Flutter 侧所有阻塞调用都走 `Isolate.run`）。

## Flutter GUI

`apps/flutter`（org `net.mieco`）：手机端 **概览 / 电芯 / 调试** 三页签（异常记录并入概览），宽屏多一个「支持型号」；深浅色主题，小米橙配色。

```
lib/ffi/mipb_ffi.dart          手写 Dart FFI 绑定 + 动态库加载器
lib/models/models.dart         数据模型（与 Rust JSON 一一对应）
lib/services/mipb_controller.dart  ChangeNotifier：连接/断开/刷新/实时刷新/事件轮询/断开检测/自动重连/导出
lib/ui/*.dart                  界面
```

功能：连接后自动 `readAll`；实时刷新（可关）；设备拔出自动检测并 3 秒后重连；导出/复制 JSON；调试台支持预设命令、自定义命令、原始帧预览与发送、收发报文日志。

macOS 侧**已关闭 App Sandbox**（`macos/Runner/*.entitlements`）：沙箱会挡住 USB HID 访问与任意路径写入，本工具需要直连设备。

自测模式（无需交互，自动连真机并截图后退出）：

```bash
cd apps/flutter && flutter build macos --debug
MIPB_SELFTEST_OUT=/tmp/mipb.png "./build/macos/Build/Products/Debug/MiPB InfoChecker.app/Contents/MacOS/MiPB InfoChecker"
# 或 scripts/dev-macos.sh --selftest（会依次截取 概览/电芯/调试台/支持型号）
```

没有设备时也能预览布局（载入一份真机快照 JSON，不连接设备）：

```bash
# 在项目根目录运行（macOS）
(cd apps/flutter && flutter build macos --debug)
MIPB_DEMO_FIXTURE="$PWD/apps/flutter/test/fixtures/readall.json" \
  "./apps/flutter/build/macos/Build/Products/Debug/MiPB InfoChecker.app/Contents/MacOS/MiPB InfoChecker"

# 手机：把快照放进 assets/data/ 并在 pubspec.yaml 里登记，然后
(cd apps/flutter && flutter build apk --debug --dart-define=MIPB_DEMO_ASSET=assets/data/demo_snapshot.json)
```

快照同时接受两种格式：导出的裸快照 `{ device, battery, cells, ... }`，以及 FFI 外层 `{ ok: true, data: { ... } }`。演示模式会标明「未连接设备」，禁用真实设备命令、实时刷新和退出数据模式，归档只读，仍可查看与导出快照。

### 界面与信息优先级

界面按「多久看一次」分层，避免手机首屏被低频字段占满：

| 层级 | 内容 | 位置 |
| --- | --- | --- |
| P0 一眼看完 | 电量、温度、电压、电流、功率、健康度、循环、电芯数、连接状态、实时刷新开关 | 概览顶部 + AppBar 计时器图标 |
| P1 诊断 | 分电芯、异常记录、电芯编码（组装厂 / 类型 / 生产日期 / 小米码 / 型号） | 电芯页；异常记录并入概览底部 |
| P2 设备档案 | 型号、SN、VID/PID、温度阈值与型号 | 概览「设备信息」（传输细节折叠） |
| P3 开发调试 | 预设命令、自定义帧、报文日志、型号库、导出 JSON | 调试台；型号库在菜单 / 导航栏 |

各平台布局：

- **手机竖屏（< 720dp）**：底部三页签 **概览 / 电芯 / 调试**，支持左右滑动切换；连接 / 断开是右下角 FAB；
  AppBar 只留标题（副标题在窄屏放不下，已去掉）；关键指标两列；低频信息用可折叠卡片（默认收起并给摘要）；
  分电芯、型号改卡片列表；调试台用紧凑 chip + 默认折叠的自定义命令；「我的充电宝」「支持的型号」收在右上角菜单。
- **平板 / 桌面（≥ 720dp）**：左侧带标签的 `NavigationRail`（概览 / 电芯 / 调试台 / 支持型号），概览 3–4 列指标、
  调试台左右分栏（命令区 / 报文日志），表格保留 `DataTable`；桌面默认窗口 1200×800。

### 我的充电宝与读取记录

- 概览顶部卡片：型号、SN 各占一行，点击即复制（底部提示「已复制型号：…」）。
- 「这是我的充电宝」标记 + 「保存本次记录」：按 SN 归档每次读取，只存会变化的字段（采集时间、电量、温度、电压、电流、
  健康度、循环、电芯数、故障码、历史异常数、分电芯电压 / 温度）。
- 每条记录显示相对上一条的变化标签（变差标红、变好标绿，历史异常恒列），点开看全部字段，可单条删除或整台清空。
- 右上角菜单「我的充电宝」列出所有归档设备（自己的默认展开）。
- 有异常记录时，异常卡片**置顶**（红色底、默认折叠带摘要），展开 / 收起带高度与箭头动画。
- 存储：应用支持目录下的 `records.json`（`{"version":1,"devices":[…]}`），每台最多保留 300 条；读写失败不影响主流程。

[界面示例](docs/screenshots/)使用脱敏快照和模拟记录渲染，展示异常卡片、复制提示、记录详情与「我的充电宝」。测试数据中的设备 SN 和电芯编码末段均为示例值。

纯 Dart 自检（不依赖 `flutter test`）：

```bash
cd apps/flutter
dart run tool/selfcheck.dart      # 动态库加载 + 全部数据模型解析（用真机快照 fixture）
dart run tool/dump_fixture.dart   # 连真机重新生成 test/fixtures/readall.json
```

桌面端界面示例见 `docs/screenshots/flutter-*.png`，包括概览、电芯、调试台、支持型号和异常记录。

### Android

Android 上 hidapi 不可用（需要 libusb / root），所以走「推送式传输」：

```
scripts/build-android.sh      # cargo-ndk 交叉编译 → android/app/src/main/jniLibs/arm64-v8a/libmipb_ffi.so
(cd apps/flutter && flutter build apk --debug)
```

- `MipbUsbPlugin.kt`（MethodChannel `net.mieco.mipb/usb` + EventChannel `…/events`）用 `UsbManager`
  枚举设备（厂商 0x2717 / 0x1A86 + HID 接口、排除键鼠）、申请权限、声明接口、读中断端点、写输出报告；
- 写方式自动选择：优先中断 OUT 端点（`bulkTransfer`），否则 HID `SET_REPORT` 控制传输（必要时前置 reportId 0x00）；
- Dart 侧 `usb_bridge.dart` 把收到的报告喂给 `mipb_feed_report`，定时（30ms）+ 每次调用后把 `mipb_take_outbound` 的帧交给 Kotlin 发送；
- 插入充电宝时系统会提示用本应用打开（`usb_device_filter.xml`）。

已在 **OPPO PKJ110（Android 17 / SDK 37）** 上真机验证：三页签滑动切换、FAB 连接/断开、菜单里的型号页、概览内异常记录均正常。
手机端界面示例见 `docs/screenshots/android-*.png`（overview / cells / console / anomalies / menu / models / connect）。

> 手机需支持 OTG（`android.hardware.usb.host`），部分机型要在系统设置里打开「OTG 连接」；充电宝要先进数据传输模式。
> 调试期建议用无线 adb（`adb connect`），把 USB-C 口留给充电宝。

---

## 平台支持

| 平台 | 方式 | 状态 |
| --- | --- | --- |
| macOS | Flutter GUI（Rust + hidapi） | ✅ 已真机验证（WPB0525S） |
| Android | Flutter GUI + 推送式传输（`UsbManager` 读写 HID） | ✅ 布局与演示已在 OPPO PKJ110 / Android 17 验证；本轮连接/退出需复验 |
| Windows x64 | Flutter GUI（Rust + hidapi） | ✅ WPB0525S 真机通信已验证（握手、全量读取、保活、普通断开后重连、主动退出数据模式）。GUI 已用演示快照启动，真机界面操作、拔插自动重连及双设备隔离待验收 |
| Linux | Flutter GUI（Rust + hidapi） | ✅ WPB0525S 真机通信与界面已验证（Omarchy / x86_64，需配置 udev 规则授权 `hidraw`）；主动退出、保活、拔插自动重连及双设备隔离待验收 |
| iOS / iPadOS | 无公开 USB HID 主机 API，**无法直连** | 只能「充电宝插电脑 + 手机经桥接查看」 |
| macOS / Windows / Linux | CLI（node-hid）；WebHID 直连（Chromium 系浏览器）；桥接 | ✅ 旧栈，已验证 |
| Android | WebHID 直连（Chrome 158+ / API 37+）；或经电脑桥接访问 | 旧栈 |


---

## 界面字体

Flutter GUI 各平台统一使用小米 [MiSans](https://hyperos.mi.com/font) 4.009（Regular / Medium / Semibold / Bold 四个官方静态字重，未修改字体文件；官方包 `MiSans.zip`）。MiSans 版权归小米所有，按《MiSans 字体知识产权许可协议》使用，许可全文见 [MiSans-LICENSE.txt](apps/flutter/assets/licenses/MiSans-LICENSE.txt) 与 [MiSans-LICENSE.pdf](apps/flutter/assets/licenses/MiSans-LICENSE.pdf)，应用内「更多 → 关于 → 字体与开源许可」也可查看。调试台十六进制报文仍使用等宽字体，MiSans 仅作为其缺字回退。

---

## 数据来源

型号库（14 个公开型号 + 1 个未公开型号）与电芯编码字典（12 家企业、90 条小米码）由 `tools/extract-data.mjs` 从官网前端资源自动提取生成，未手抄：

- 页面：<https://powerbank.mieco.net/>
- 资源前缀：`https://cdn.cnbj1.fds.api.mi-img.com/eco--usb-device-web/static/assets/`
  - `XiaomiPowerBankPanel-*.js`（协议与界面文案）
  - `ModelData-*.js`（型号库）

---

## 与官网的差异

- **未复刻**官方的反调试（检测 devtools 后断开设备）与移动端 UA 拦截；本工具不限制调试。
- **新增**：CLI、离线报文解析、报文录制、调试台自定义帧、桥接服务、PWA 离线安装。
- 官网在部分型号（如 WPB1007ZX）上容忍 `0x13` 的 CRC 错误并过滤异常时间戳的记录，本工具保留同样策略。

---

## 已知限制

- WebHID 直连路径需要用户在系统设备选择器中手动选择设备，无法自动化验证；桥接路径已完整实测。
- 设备必须先连按 8 次按键进入数据传输模式；若意外退出，重新连按 8 次即可。
- 型号库与电芯编码字典来自官网前端资源，官网更新后运行 `npm run sync-data`，一次更新 TS、Rust 与 Flutter 数据并比较三端内容。
- Flutter 动态库目前靠加载器按路径查找。Windows 与 Linux 已由 CMake 自动随包安装（Windows 放 exe 旁，Linux 放 `bundle/lib/`），Android 已由 `scripts/build-android.sh` 放进 `jniLibs`；macOS 发布脚本将通用动态库放入 `Contents/Frameworks`。
- Android 只编译了 `arm64-v8a`；需要 32 位设备时用 `ABIS="arm64-v8a armeabi-v7a" scripts/build-android.sh`。
- iOS 端未实现（系统无公开 USB HID 主机 API，无法直连）。
- Android 写报告依赖设备端点：优先中断 OUT 端点，实测小米充电宝可用；若某机型只有控制传输，会自动回退到 HID `SET_REPORT`。
- macOS 版关闭了 App Sandbox，因此无法上架 Mac App Store（可自行签名分发）。
- 真机输入与预期字段集中在 `testdata/protocol-vectors.json`，Rust 与 TypeScript 测试各自解析同一份向量；传输层测试仍各自保留。

## 代码与资源许可

项目自有代码采用 [MIT 许可](LICENSE)，版权归 BeetMan 所有。MiSans 适用[官方字体许可](apps/flutter/assets/licenses/MiSans-LICENSE.txt)。型号数据、电芯编码字典和第三方组件的权利归各自权利人所有，来源见[数据来源](#数据来源)。
