# MiPB-Infochecker 修复任务书

目标是让设备身份、读数、归档和界面提示相互一致。Rust 是协议权威实现，Flutter 是主界面，保留 TypeScript CLI 与 Web。每个任务连同回归测试独立交付。预计开发 15～22 小时，真机验证另计。

## 分派与合并顺序

| 任务 | 优先级 | 工作范围 | 依赖 | 工时 |
|---|---|---|---|---|
| A | P0 | Flutter 记录持久化与变化提示 | 可立即开始 | 2～3 h |
| B | P0 | Rust、TS 协议及 Flutter 历史显示 | 可立即开始 | 2～3 h |
| C | P0 | Flutter 连接、授权与重连 | 可立即开始 | 3～4 h |
| D | P0 / P1 | 推送式断开、调试台 | FFI 可先做，Flutter 接入排在 C 后 | 2～3 h |
| E | P0 / P1 | CLI 桥接与 Web | 可立即开始 | 2～3 h |
| F | P1 | Flutter 布局、快照与演示 | C、D 合并后接入控制器 | 2～3 h |
| G | P2 | 共享测试数据、资源同步、文档与集成 | A～F 接口确定后 | 2～3 h |

**四人并行安排**：第一批分别处理 A、B、C、E。A 完成后可接 D 的 Rust 部分，C 交接后由 D 接管控制器，随后 F 接管。G 统一修改 README 和数据脚本。优先交付 A、B、C 及 D、E 中的 P0 部分。

**共享文件归属**：路径均相对仓库根目录。下文 Flutter 路径以 `apps/flutter/lib/` 为根。`services/mipb_controller.dart` 与 `ui/home_shell.dart` 按 C → D → F 串行修改。A 通过记录仓库返回值或异常传递保存结果，B 负责历史模型及 `ui/history_tab.dart`，两者避免同时修改 `ui/overview_tab.dart`。B 若要改 FFI 的 readAll 参数，先与 D 划分 `crates/mipb-ffi/src/lib.rs` 的修改范围。各任务使用独立测试文件或现有对应测试模块。

## A · 读取记录与健康度

**入口**　`services/record_store.dart` 的 load、_persist、addRecord、computeDeltas，`ui/overview_tab.dart` 的保存提示，`ui/records_tab.dart` 的删除与清空。

- 区分首次使用、读取失败、内容无法解析。已有仓库无法读取时保留原文件，提示归档不可用，设备读取仍可使用。
- 同目录写临时文件，完成后替换原文件。保存、标记、删除、清空使用同一写入路径，按操作顺序落盘。写入失败时保留上次成功状态，界面给出可重试提示。
- 保持 records.json v1、按 SN 归档、每台最多 300 条。健康度下降标红、上升标绿，历史异常数始终列出，普通测量值保持中性。

**验收**　从空目录保存并重新加载。用损坏的 JSON 和不可写入的目标分别模拟读写失败，确认旧文件未被覆盖且没有成功提示。连续保存第 301 条后仅淘汰最早一条，另一台设备不受影响。覆盖健康度升降与不变。

## B · 电芯编号、历史异常与握手状态

**入口**　`crates/mipb-core/src/{client,decoders}.rs`、`packages/protocol/src/{client,decoders}.ts`、Flutter 的 `models/models.dart`、`ui/history_tab.dart`。测试放在两套协议各自的 tests 或 test 目录。

- 分电芯响应不含起始编号。按请求 start 加响应中的位置计算编号，独立解码默认从 1 开始。已复现 getCellStatus(2, 2) 得到 index 1。
- 历史分页遇到非零设备状态或后续页超时时，保留有效记录并显示读取不完整和失败原因。实际断连或主动取消须继续上报给连接层。沿用已有 status，若需要扩展返回字段，同步 Rust JSON、TS 和 Dart。
- 区分零条、全部被过滤、部分失败和完整读取。WPB1007ZX 仅有 filtered 数据时仍能展开查看。摘要按有效记录展示，去重时同步去除重复提醒。零条历史不代表当前电芯正常。
- 完整刷新更新 Hello 充电状态。首次连接已握手时复用该次结果，避免首读重复握手。保活与主动读取分开处理。

**验收**　两端用相同输入查询 2～2、2～3、1～全部。模拟 8 条历史，首批 7 条成功，第二批分别返回失败码、超时、断连，核对部分结果与断连行为。用现有 WPB1007ZX 无效时间戳样例验证过滤明细。两次读取间改变模拟充电状态，核对导出 JSON。

## C · 设备身份、权限与重连

**入口**　`services/mipb_controller.dart` 的 connect、_connectUsb、_onDeviceLost、_scheduleReconnect、disconnect，`services/usb_bridge.dart`、`ui/connect_hint.dart`。Android 原生入口为 MipbUsbPlugin.kt。

- 手动连接取消旧重连任务。区分用户主动关闭、拒绝授权、首次连接失败和已建立会话意外中断。仅可恢复的中断自动重试，保留现有 3 秒间隔。
- 保存手选路径和成功握手的 SN。重连优先原路径，确认 SN 后再发布快照。路径变化时仅在能确认原设备的情况下恢复，身份不明确时等待用户选择。不要向其他候选设备反复申请授权。
- 手动断开、拔出和连接失败时释放旧句柄、订阅和定时器。失败的身份匹配只关闭本地连接，不能让另一台设备退出数据模式。

**验收**　两台设备中选择第二台，拔掉后第一台不能接管会话或被写入原设备归档。原设备重新出现可恢复。拒绝授权后跨过两个重连周期无新弹窗。主动断开后不重连，再次手动连接成功后仍可自动恢复。

## D · 推送式关闭与调试台

**入口**　`crates/mipb-ffi/src/{lib,push}.rs`、`crates/mipb-ffi/tests/push.rs`、`crates/mipb-core/src/{client,frame}.rs`、Flutter 的 `ffi/mipb_ffi.dart`、`services/mipb_controller.dart`、`ui/{home_shell,console_tab}.dart`。

**P0 关闭语义**　当前 close_session_json 先移除句柄，PushTransport.close 随后清空出站队列。推送式宿主无法再取走断开帧。

- 推送式会话采用两步关闭。停止保活，发送 0x05，等待宿主实际写完，再以 send_disconnect=false 释放句柄。推送式直接调用 close(true) 时返回明确错误并保留句柄，提示调用方按上述顺序操作。桌面直连保留 close(true) 的发送行为。
- 菜单和调试台的主动退出共用同一路径。普通断开不发送 0x05。将宿主写入失败传回界面，不能把排队成功当作发送成功。0x05 无设备应答，成功依据为传输写入完成。

**P1 调试台**　预览只展示帧。Hello 预览与等待响应的请求使用相同构造规则，固定时间下字节一致。保留原始帧发送能力。报告上限 32 字节，普通命令载荷最多 28 字节，超长时发送前提示。

**验收**　模拟宿主记录出站序列，普通关闭无断开帧，主动退出恰好写出一次 0x05，写失败无成功提示。直接 close(true) 的推送式错误可恢复。预览不触发 write，固定时钟核对 Hello，覆盖 28/29 字节载荷边界。

## E · CLI 桥接与 Web

**入口**　`apps/cli/src/{index,bridge,transport}.ts`、`apps/web/src/{App.tsx,hooks/useDevice.ts,transport/bridge.ts}`。

- **P0**　HID 出错时停止保活，更新实际连接状态，向 SSE 客户端发送断开状态。浏览器消费状态事件，异常断开时关闭旧 EventSource、释放会话并停止刷新。桥接服务仍在线时也能反映 USB 已拔出。
- **P1**　/api/write 复用 padReport，拒绝超过 32 字节的输入。README 示例 A5 01 00 9D 已复现只向传输层写出 4 字节。报告补齐至 32 字节后，由 node-hid 单独添加 reportId。
- **P1**　桥接托管页面以当前来源为默认服务地址，保留显式 bridge 参数和开发服务器的本机默认值。CLI 显示的访问地址包含实际端口，正确编码 token。监听所有网卡时说明手机需使用电脑局域网地址。

**验收**　临时端口启动模拟桥接，断开后 /api/status 返回 connected=false，/api/write 返回 503，旧 SSE 不再影响新会话。验证示例短帧补零、32 字节原样写出、33 字节不写入。用非默认端口和局域网地址验证页面默认连接目标。

## F · 布局与快照

**入口**　`ui/home_shell.dart`、`services/mipb_controller.dart`、`ui/console_tab.dart`、`apps/flutter/test/fixtures/readall.json`。

- 从宽屏型号页缩到 720dp 以下时回到概览。其他页尽量保持当前选择，确保 PageView 和导航选中项一致。
- 演示加载同时接受导出的裸快照和现有 FFI 外层 data 格式。桌面正常启动读取 MIPB_DEMO_FIXTURE，移动端保留 MIPB_DEMO_ASSET。初始化完成后再加载演示数据。
- 演示态明确标识，禁用真实设备命令、实时刷新和退出数据模式，保留快照查看与导出。

**验收**　从各页跨越 719/720dp 边界再切回，核对页面和导航。用现有 fixture 加载、导出、重新载入，核对 SN、电量、分电芯和历史记录。未连接设备时验证桌面环境变量可直接进入演示。

## G · 数据同步与集成

**入口**　`tools/extract-data.mjs`、`tools/export-data-json.ts`、`packages/protocol/src/data/`、`crates/mipb-core/data/`、`apps/flutter/assets/data/`、`README.md`、根目录 `.gitignore`。

- 提取两套测试中重复的真机输入和预期字段，复用同一份向量。两端独立解析并断言，保留各自的传输测试。
- 串联现有提取、导出工具，一次更新 TS、Rust 与 Flutter 数据。以同批输入比较型号和字典内容，发现差异时修正导出映射。
- README 同步推送关闭约定、快照格式、手机访问方法和实际验证平台。手机示例用电脑局域网 IP、实际端口与 token。忽略依赖、构建产物及机器本地配置，保留锁文件和测试 fixture。

## 集成验证与交付

按改动范围执行对应命令。命令默认从仓库根目录运行。

| 目标 | 命令 | 失败时处理 |
|---|---|---|
| 协议、分页、推送与会话行为 | `cargo test --workspace --locked` | 根据失败向量或出站序列定位 B、D |
| TS 协议及桥接行为 | `npm test` | 检查编号、报告长度与断开事件。确保新增测试在 Vitest 收集范围内 |
| Web、CLI、桌面接口一致性 | `npm run typecheck` | 对齐返回字段和调用方 |
| Flutter 与当前 Rust 动态库互通 | `cargo build --release -p mipb-ffi && (cd apps/flutter && dart run tool/selfcheck.dart)` | 检查动态库加载和 Dart 字段映射 |
| Flutter 记录、连接和布局 | `cd apps/flutter && flutter test` | 按失败用例处理 A、C、D、F |
| Android 交付 | `scripts/build-android.sh && (cd apps/flutter && flutter build apk --debug)` | 检查 NDK、ABI、动态库及插件接入 |

真机验证覆盖桌面拔插、双设备重连、Android 拒绝权限、普通断开和主动退出。主动退出放在最后，设备退出数据模式后需要重新连按 8 次按键。

每个任务交付时注明修改文件、行为变化、实际通过的测试和待真机验证项。涉及公共接口的任务同时给出调用示例，供 G 汇总。

## 已知限制

当前目录没有 Git 元数据。多人共享同一目录时按上述文件归属交接，避免覆盖彼此修改。已有基线为 Rust 35 项、TypeScript 33 项通过，类型检查和 Dart 快照自检通过。README 记录本机 Flutter 测试编译可能停滞，若遇到该限制，保留未运行的 Widget 用例并在可用环境补跑。Dart 快照自检只覆盖动态库加载与模型解析。
