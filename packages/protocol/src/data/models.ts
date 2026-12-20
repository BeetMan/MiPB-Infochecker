// 本文件由 tools/extract-data.mjs 自动生成（数据取自 powerbank.mieco.net 公开前端资源），请勿手改。

export interface PowerBankModel {
  /** 设备 Hello 响应中的型号 ID（小端 2 字节） */
  id: number;
  name: string;
  nameEn: string;
  /** 机身型号，如 WPB0525S */
  model: string;
  /** 官方要求的「指定 USB-C 口」 */
  connection: string;
  /** 是否在官网支持型号列表中展示 */
  isShow: boolean;
  tempRange: string;
  supportsQI2?: boolean;
}

export const MODELS: PowerBankModel[] = [
  {
    "id": 9,
    "name": "小米金沙江充电宝 超薄磁吸 10000 45W",
    "nameEn": "Xiaomi UltraThin Magnetic Power Bank 10000 25W",
    "model": "WPB1025S",
    "connection": "C1",
    "isShow": true,
    "tempRange": "-20℃~60℃",
    "supportsQI2": false
  },
  {
    "id": 16,
    "name": "小米金沙江充电宝 超薄磁吸 10000 45W",
    "nameEn": "Xiaomi UltraThin Magnetic Power Bank 10000 25W",
    "model": "WPB1026S",
    "connection": "C1",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 10,
    "name": "小米金沙江充电宝 超薄磁吸 5000 27W",
    "nameEn": "Xiaomi UltraThin Magnetic Power Bank 5000 25W",
    "model": "WPB0525S",
    "connection": "C1",
    "isShow": true,
    "tempRange": "-20℃~60℃",
    "supportsQI2": false
  },
  {
    "id": 11,
    "name": "小米充电宝 磁吸支架 10000 7.5W 2026版",
    "nameEn": "Xiaomi Magnetic Power Bank 10000 with Built-in Stand 2026",
    "model": "WPB1007ZX",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 12,
    "name": "小米充电宝 磁吸自带线 10000 45W",
    "nameEn": "Xiaomi Magnetic Power Bank 10000 25W (Integrated Cable) 2027",
    "model": "WPB1025",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃",
    "supportsQI2": true
  },
  {
    "id": 3,
    "name": "小米充电宝 自带线 20000 45W",
    "nameEn": "Xiaomi Power Bank 20000 45W Boost (Integrated Cable) ",
    "model": "PB2045MI",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 5,
    "name": "小米充电宝 自带线 20000 67W",
    "nameEn": "Xiaomi 67W Power Bank 20000 (Integrated Cable) 2027",
    "model": "PB2067MI",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 19,
    "name": "小米金沙江充电宝 超薄磁吸 10000 45W",
    "nameEn": "Xiaomi UltraThin Magnetic Power Bank 10000 25W",
    "model": "WPB1025S",
    "connection": "C1",
    "isShow": false,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 18,
    "name": "小米充电宝 自带线 20000 22.5W",
    "nameEn": "Xiaomi Power Bank 20000 (Integrated Cable) 2027",
    "model": "PB2021",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 14,
    "name": "小米自带线充电宝 20000 22.5W 2026",
    "nameEn": "Xiaomi Power Bank 20000 (Integrated Cable)",
    "model": "PB2020",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 13,
    "name": "小米自带线充电宝 10000 口袋版 2026",
    "nameEn": "Xiaomi Power Bank 10000 (Integrated Cable)",
    "model": "P15",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 17,
    "name": "小米自带线充电宝 10000 口袋版",
    "nameEn": "Xiaomi Power Bank 10000 (Integrated Cable) 2027",
    "model": "P17",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 1,
    "name": "小米自带线充电宝 10000 67W",
    "nameEn": "Xiaomi 67W Power Bank 10000 (Integrated Cable)",
    "model": "PB1067MI",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 7,
    "name": "小米充电宝 伸缩线 10000 55W",
    "nameEn": "Xiaomi Power Bank 10000 55W (Retractable Cable)",
    "model": "NPB1055R",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~60℃"
  },
  {
    "id": 6,
    "name": "小米充电宝 Pro 25000 250W",
    "nameEn": "Xiaomi Power Bank Pro 25000 250W",
    "model": "P25",
    "connection": "C2",
    "isShow": true,
    "tempRange": "-20℃~70℃"
  }
];

export function findModel(id: number | string | null | undefined): PowerBankModel | null {
  if (id === null || id === undefined) return null;
  const n = typeof id === 'string' ? Number.parseInt(id.replace(/^0x/i, ''), 16) : id;
  if (!Number.isFinite(n)) return null;
  return MODELS.find((m) => m.id === n) ?? null;
}
