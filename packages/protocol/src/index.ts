/**
 * @mipb/protocol —— 小米移动电源 HID 协议核心。
 *
 * 纯 TypeScript、零依赖、不依赖任何运行环境 API，
 * 可直接被 Node（CLI）、浏览器（WebHID）、WebView/桥接、Flutter/Rust 移植复用。
 */
export * from './constants.js';
export * from './frame.js';
export * from './faults.js';
export * from './batteryCode.js';
export * from './decoders.js';
export * from './client.js';
export * from './format.js';
export * from './types.js';
export { MODELS, findModel, type PowerBankModel } from './data/models.js';
export {
  BATTERY_TYPE,
  DAY_CODE,
  ENTERPRISE_EN,
  ENTERPRISE_ZH,
  MI_CODE_INFO,
  MONTH_CODE,
  PRODUCT_TYPE,
  YEAR_CODE,
  type MiCodeInfo,
} from './data/batteryCodeMaps.js';
