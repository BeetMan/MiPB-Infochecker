# MiPB InfoChecker 应用开发

[下载与首次连接](../../README.md) · [USB 协议与 FFI](../../docs/protocol.md) · [打包与签名](../../docs/release.md) · [真机验收](../../docs/device-acceptance.md)

应用使用 Flutter 构建，桌面端由 Rust 通过 hidapi 访问设备。Android 端由 Kotlin 处理 USB 权限和读写，再将报告交给同一个 Rust 核心。发布流程使用 Flutter 3.50.2，Dart 版本要求见 [pubspec.yaml](pubspec.yaml)。

## 本地启动

命令从仓库根目录执行。安装 Rust 和 Flutter 后，用 `flutter doctor` 确认目标平台的工具链可用。

### macOS

安装 Xcode。以下命令构建 Rust 动态库和桌面应用，打开仓库中的[脱敏快照](test/fixtures/readall.json)。

```bash
MIPB_DEMO_FIXTURE="$PWD/apps/flutter/test/fixtures/readall.json" scripts/dev-macos.sh
```

直接执行 `scripts/dev-macos.sh` 进入正常连接模式。应用未启用 App Sandbox，发布脚本会把通用版动态库嵌入 `Contents/Frameworks`。

### Windows x64

安装 PowerShell 7、Visual Studio 的「使用 C++ 的桌面开发」工作负载和 x64 MSVC Rust 工具链。

```powershell
pwsh scripts/dev-windows.ps1 -DemoFixture apps/flutter/test/fixtures/readall.json
```

省略 `-DemoFixture` 进入正常模式。`-Release` 构建发布版，`-NoRun` 只构建。CMake 会将 `mipb_ffi.dll` 放到程序旁边。

### Linux x86_64

Ubuntu 24.04 上的构建依赖包括 clang、CMake、Ninja、pkg-config、libgtk-3-dev、libudev-dev 和 libstdc++-14-dev。CMake 会把 Rust 库复制到应用的 `lib` 目录。

```bash
cargo build --locked --release -p mipb-ffi
cd apps/flutter
MIPB_DEMO_FIXTURE="$PWD/test/fixtures/readall.json" flutter run -d linux
```

真机连接用 `flutter run -d linux`。设备权限见 [Linux 使用说明](../../README.md#windows-与-linux-使用说明)。

### Android ARM64

准备 Android SDK、NDK、JDK 和 cargo-ndk。手机需支持 USB Host，调试时可用无线 ADB 将 USB-C 接口留给充电宝。

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
ABIS=arm64-v8a scripts/build-android.sh
(cd apps/flutter && flutter build apk --debug)
```

要随调试包演示，将脱敏快照复制到 `apps/flutter/assets/data/demo_snapshot.json`，在 `pubspec.yaml` 的 `flutter.assets` 登记路径，构建时传入 `--dart-define=MIPB_DEMO_ASSET=assets/data/demo_snapshot.json`。正式包不包含演示快照。

## 演示与截图

桌面应用读取环境变量 `MIPB_DEMO_FIXTURE` 指向的 JSON。支持完整导出的裸快照和带 `ok`、`data` 字段的 FFI 响应。演示模式会显示「演示模式 · 未连接设备」。此时能查看及导出快照，归档只读，实时刷新和设备命令不可用。

设置 `MIPB_SELFTEST_OUT` 后，桌面应用依次截图并退出。宽屏会输出概览、电芯、调试台、支持型号四张 PNG。以下命令只使用示例数据。

```bash
MIPB_DEMO_FIXTURE="$PWD/apps/flutter/test/fixtures/readall.json" \
MIPB_SELFTEST_OUT=/tmp/mipb.png scripts/dev-macos.sh --selftest
```

单独使用 `--selftest` 会尝试连接真实设备。分享前请检查截图中的设备序列号和电芯编码。

## 测试与自检

```bash
cargo test --locked --workspace
cargo build --locked --release -p mipb-ffi
cd apps/flutter
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
dart run tool/selfcheck.dart
```

`tool/selfcheck.dart` 检查动态库加载、设备枚举接口和示例快照解析。动态库加载器会查找随包分发的库和仓库内的 `target/release`、`target/debug`。要验证某个独立安装包，可将 `MIPB_LIB_DIR` 指向实际包含库文件的目录。

接入设备后，可在仓库根目录运行 `cargo run -p mipb-ffi --example probe`，或在 `apps/flutter` 运行 `dart run tool/dump_fixture.dart /绝对路径/snapshot.json` 保存本次结果。两者都保留设备的数据传输模式。请将含真实设备编号的快照保存在仓库外。

## 代码结构

| 入口 | 职责 |
| --- | --- |
| [Rust 协议核心](../../crates/mipb-core) · [C ABI](../../crates/mipb-ffi) | 编解码、会话、保活、设备通信 |
| [Dart 绑定](lib/ffi/mipb_ffi.dart) · [数据模型](lib/models/models.dart) | 加载动态库，将返回的 JSON 转换为设备、读数和报文 |
| [MipbController](lib/services/mipb_controller.dart) | 连接、刷新、意外断开后的重连、报文轮询和导出 |
| [RecordStore](lib/services/record_store.dart) | 在应用支持目录维护 `records.json`，每个序列号最多保留 300 条 |
| [HomeShell](lib/ui/home_shell.dart) · [PageTabs](lib/ui/page_tabs.dart) | 在 720 dp 切换底栏和侧栏。宽屏调试台的命令和日志独立滚动 |
| [界面主题](lib/ui/theme.dart) · [滚动布局](lib/ui/scroll_surface.dart) | 深浅色、字号、安全区和顶栏模糊 |
| [Android USB 插件](android/app/src/main/kotlin/net/mieco/mipb_infochecker/MipbUsbPlugin.kt) | 通过 `UsbManager` 枚举、授权和收发报告。优先用中断 OUT 端点，必要时使用 `SET_REPORT` |

十六进制报文优先使用等宽字体。其余界面使用 MiSans 4.009 的 Regular、Medium、Semibold 和 Bold 字重。许可全文见 [文本版](assets/licenses/MiSans-LICENSE.txt)和 [PDF 版](assets/licenses/MiSans-LICENSE.pdf)。
