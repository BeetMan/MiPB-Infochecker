# USB 协议与 Rust FFI

[返回项目首页](../README.md) · [Flutter 宿主](../apps/flutter/README.md) · [命令行与 Web](cli.md)

桌面版与 Android 共用 [mipb-core](../crates/mipb-core/src)。[mipb-ffi](../crates/mipb-ffi/src/lib.rs) 提供 C ABI。TypeScript 和 Rust 实现分别解析同一份[测试向量](../testdata/protocol-vectors.json)，各自测试传输层。

## 帧格式

`0xA5 | cmd | len | payload | CRC8`

`len` 为载荷字节数。CRC-8 覆盖帧头、命令、长度与载荷，使用多项式 `0x07`、初值 `0`，高位优先。输出报告长 32 字节，普通命令最多携带 28 字节载荷，余下位置补零。实测设备输入报告长 64 字节。处理报告 ID 的逻辑见 [frame.rs](../crates/mipb-core/src/frame.rs)。

| 请求 | 响应 | 内容 | 单次等待 |
| --- | --- | --- | --- |
| `0x00` | `0x10` | 握手。型号 ID（2 字节小端）、SN（20 字节）、充电状态和尾部扩展 | 1 秒 |
| `0x01` | `0x11` | 18 字节电池组信息，含电量、健康度、循环、温度、电压、电流、故障码 | 1 秒 |
| `0x02` | `0x12` | 每颗电芯 5 字节，依次为温度 int8、电压 u16、电流 i16 | 8 秒 |
| `0x03` | `0x13` | 每条历史异常 8 字节，依次为时间戳 u32、电芯号、状态字节、数值 u16 | 每批 2 秒 |
| `0x04` | `0x14` | 电芯编码，含状态、序号和 ASCII 文本 | 5 秒 |
| `0x05` | — | 退出数据传输模式 | 无需等待响应 |
| `0x08` | `0x18` | 电芯温度阈值与型号，默认在型号 ID 大于 14 时查询 | 5 秒 |
| `0x0A` | — | 心跳 | 实测无响应 |

握手请求为 `A5 00 0D`，后接 4 字节小端时间戳（Unix 秒数加 28800）、9 字节 `xiaomi-pb` 和 CRC8。会话每 15 秒用握手命令保活。每个请求默认最多尝试 3 次，重试间隔从 500 ms 起按指数增长。历史异常每批读取 7 条。具体参数见 [constants.rs](../crates/mipb-core/src/constants.rs)。

桌面枚举会匹配小米 `0x2717` 和沁恒 `0x1A86`，并排除键盘、鼠标等设备。Android 由 [USB 插件](../apps/flutter/android/app/src/main/kotlin/net/mieco/mipb_infochecker/MipbUsbPlugin.kt) 处理授权和传输。

## Rust 模块

| 模块 | 内容 |
| --- | --- |
| `frame.rs` | CRC8、帧构造/解析、`strip_report_id`、`unix_to_iso8601` |
| `decoders.rs` | 握手 / 电池组 / 分电芯 / 电芯编码 / 历史异常 / 温度阈值 |
| `client.rs` | 与传输层无关的握手、超时重试、历史分批去重、`readAll`、保活、断开 |
| `data.rs` | 型号库与电芯编码字典（`include_str!` 共享 JSON，与 Flutter 资源同源） |
| `battery_code.rs` / `faults.rs` | 电芯编码解析、故障码文案 |

## C ABI

返回字符串的函数将结果编码为 JSON，调用方使用 `mipb_free_string` 释放。成功响应包含 `{"ok":true,"data":...}`，失败响应包含 `{"ok":false,"error":"..."}`。会话调用还可以通过 `aborted` 识别取消操作。句柄在进程内共享，Flutter 通过后台 Isolate 执行阻塞调用。

| 函数 | 说明 |
| --- | --- |
| `mipb_version` | 核心版本 |
| `mipb_list_devices` | 枚举本机 HID 设备（筛选小米/沁恒，排除键盘鼠标） |
| `mipb_open(path\|NULL)` | 用 hidapi 打开设备（`NULL` = 自动挑第一个） |
| `mipb_open_external(write,read,close,ctx)` | 用宿主回调打开，适用于宿主同步返回数据的场景 |
| `mipb_open_push(name,vid,pid)` | 创建推送式会话，由宿主传入报告并取走待发帧 |
| `mipb_feed_report(handle,hex)` | 宿主送入一个输入报告 |
| `mipb_take_outbound(handle,max)` | 取走待发送的帧（已补零 32 字节） |
| `mipb_fail_transport(handle,msg)` | 宿主侧出错（拔出 / 读写失败），触发断开事件 |
| `mipb_call(handle,method,args)` | 会话方法，见下 |
| `mipb_drain_events(handle,max)` | 批量取事件（`frame` / `log` / `disconnect`） |
| `mipb_close(handle,send_disconnect)` | 关闭会话，退出数据传输模式的顺序见下文 |
| `mipb_free_string` | 释放返回的字符串 |

`mipb_call` 可用方法包括 `hello`、`battery`、`cells`、`cellId`、`tempModel`、`history`、`readAll`、`sendRaw`、`buildFrame`、`sendCommand`、`request`、`keepalive`、`abort`、`status` 和 `models`。

## 连接生命周期

- 普通断开用 `mipb_close(handle, false)` 释放会话，保留设备的数据传输模式。桌面直连需要主动退出时可传 `true`，由协议核心发送 `0x05`。
- Android 的 [USB 桥接](../apps/flutter/lib/services/usb_bridge.dart) 通过 `net.mieco.mipb/usb` 与事件通道收发报告。Dart 将输入传给 `mipb_feed_report`，在调用结束后及每隔 30 ms 从 `mipb_take_outbound` 取待发帧，再由 Kotlin 写入设备。
- 推送式会话退出数据传输模式时，先停保活并发送 `0x05`，等宿主确认写入完成后再调用 `mipb_close(handle, false)`。直接传 `true` 会返回可恢复错误并保留句柄。

## 型号与电芯编码

[型号库](../apps/flutter/assets/data/models.json)收录 14 款公开型号和 1 款隐藏型号。[编码字典](../apps/flutter/assets/data/battery_code_maps.json)含 12 家企业和 90 条小米码。数据来自[小米充电宝详情查询](https://powerbank.mieco.net/)页面的 `XiaomiPowerBankPanel` 与 `ModelData` 资源。

- 型号库中 WPB0525S 的中文名称标注 27W，WPB1025、WPB1025S 和 WPB1026S 标注 45W。这四款的英文名称都标注 25W。应用保留原始名称，概览功率按采样电压与有符号电流计算。
- WPB1007ZX 的历史记录响应有专门的兼容处理。默认只对这个型号的 `0x13` 帧容忍 CRC 错误，并过滤早于设定时间下限的记录。

在仓库根目录运行 `npm run sync-data`，由[提取脚本](../tools/extract-data.mjs)更新数据，再[同步并比较](../tools/sync-data.mjs) TypeScript、Rust 和 Flutter 的数据。仅使用本地源数据时运行 `npm run sync-data:offline`。
