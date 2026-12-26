# 命令行、Web 与局域网桥接

[返回项目首页](../README.md) · [原生应用开发](../apps/flutter/README.md) · [USB 协议](protocol.md)

Windows、macOS、Linux 和 Android 安装包使用 Flutter 与 Rust。脚本采集、离线解析和浏览器访问可以使用仓库中独立的 TypeScript 工具。

## 准备

安装 Node.js 和 npm，在仓库根目录运行命令。`node-hid` 负责桌面端 USB 通信。

```bash
npm ci
npm run cli -- models
npm run cli -- decode "A5111200010000640000000000001164185C110000AD"
```

以上两条 CLI 命令无需设备。示例响应来自[脱敏快照](../apps/flutter/test/fixtures/readall.json)，解析结果包括健康度 100%、温度 24 °C 和电压 4444 mV。

## 连接与采集

按[首次连接](../README.md#首次连接)选择指定接口并进入数据传输模式。先关闭其他占用设备的客户端。

```bash
npm run cli -- devices
npm run cli -- info --no-disconnect
npm run cli -- info --json --out snap.json --no-disconnect
npm run cli -- watch --interval 2000
```

`info` 等命令默认在结束时让充电宝退出数据传输模式。接着做下一次读取时，加 `--no-disconnect` 可保持设备的数据传输模式。可用 `--path <HID 路径>` 或 `--pid <产品 ID>` 选择设备，用 `--verbose` 查看收发报文。

```bash
npm run cli -- raw "A5 01 00 9D"
npm run cli -- record --duration 30 --out traffic.jsonl
```

`raw` 示例发送电池组信息请求。`record` 录制收发报文，省略时长时按 Ctrl+C 停止。完整快照和录制文件可能包含设备序列号及电芯编码。

## Web 界面

`apps/web` 提供设备信息、分电芯、历史异常和调试台，支持实时刷新和 JSON 导出。构建后可通过电脑上的桥接服务提供页面。

```bash
npm run build
npm run cli -- serve --port 8765
```

用同一台电脑上的浏览器打开 [http://127.0.0.1:8765](http://127.0.0.1:8765)。通过桥接访问时，由电脑上的 CLI 持有 USB 连接。浏览器支持 WebHID 时，也可以用 `npm run web` 启动开发页面，点「建立连接」，在设备选择器中直接选择 `XiaomiPowerBank`。

## 桥接服务

桥接服务默认只监听本机。要从手机或其他电脑访问，启动时指定监听地址和访问密钥，页面地址改用连接充电宝的电脑的局域网 IP。

```bash
npm run cli -- serve --host 0.0.0.0 --port 9011 --token 'a+b&c'
```

假设电脑地址是 `192.168.1.8`，示例链接为 `http://192.168.1.8:9011/?token=a%2Bb%26c`。将示例密钥换成自己的值，URL 中的特殊字符需要编码。桥接托管的页面默认访问当前来源，Vite 开发服务器默认连接 `http://127.0.0.1:8765`。

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| GET | `/api/status` | 读取设备和连接状态 |
| GET | `/api/events` | 接收 `status`、`report` 和 `tx` 事件（SSE） |
| POST | `/api/write` | 写入原始帧，例如 `{"hex":"A5 01 00 9D"}`。不足 32 字节会补零，超过 32 字节会拒绝 |

配置密钥后，请求通过 `x-mipb-token` 请求头或 `token` 查询参数传入密钥。可用 `--no-device` 仅提供静态页面。

## 维护

```bash
npm test
npm run typecheck
npm run build
```

[协议库](../packages/protocol)与 Rust 共用[测试向量](../testdata/protocol-vectors.json)。[命令行和桥接服务](../apps/cli)与 [Web 页面](../apps/web)复用 TypeScript 协议库。[Electron 桌面壳](../apps/desktop)保留供参考，当前桌面安装包由 Flutter 构建。
