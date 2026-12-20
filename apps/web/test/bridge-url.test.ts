import { describe, expect, it } from 'vitest';
import { defaultBridgeBaseUrl } from '../src/transport/bridge.js';

describe('桥接页面默认服务地址', () => {
  it('显式 bridge 参数优先', () => {
    expect(
      defaultBridgeBaseUrl({
        search: '?bridge=http://10.0.0.8:9011&token=abc',
        origin: 'http://192.168.1.8:9011',
        isDevServer: false,
      }),
    ).toBe('http://10.0.0.8:9011');
  });

  it('开发服务器保持本机默认端口', () => {
    expect(
      defaultBridgeBaseUrl({
        search: '',
        origin: 'http://127.0.0.1:5173',
        isDevServer: true,
      }),
    ).toBe('http://127.0.0.1:8765');
  });

  it('桥接托管页使用当前来源，包括非默认端口和局域网地址', () => {
    expect(
      defaultBridgeBaseUrl({
        search: '?token=abc',
        origin: 'http://192.168.1.8:9011',
        isDevServer: false,
      }),
    ).toBe('http://192.168.1.8:9011');
  });
});
