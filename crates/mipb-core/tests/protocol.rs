//! 协议层单元测试：直接复用 TypeScript 版 `packages/protocol/test/protocol.test.ts`
//! 的真机（WPB0525S）报文作为 golden 向量，保证两端实现逐字节一致。

use mipb_core::battery_code::{parse_battery_code, ParsedBatteryCode};
use mipb_core::constants::{cmd, resp, OUTPUT_REPORT_SIZE};
use mipb_core::decoders::{
    decode_battery_id, decode_battery_info, decode_cell_status, decode_cell_status_from, decode_cell_temp_model,
    decode_hello, decode_history,
};
use mipb_core::frame::{build_command, build_hello, crc8, crc8_range, from_hex, parse_frames, to_hex};

/// 真机（WPB0525S）抓取的输入报告：64 字节，帧后补零
fn rx_battery() -> Vec<u8> {
    from_hex("A5 11 12 00 01 00 00 64 00 00 00 00 00 00 11 64 18 78 11 09 01 81").unwrap()
        .into_iter()
        .chain(std::iter::repeat(0u8).take(42))
        .collect()
}

fn rx_cells() -> Vec<u8> {
    from_hex("A5 12 06 00 18 78 11 08 01 B1")
        .unwrap()
        .into_iter()
        .chain(std::iter::repeat(0u8).take(55))
        .collect()
}

fn rx_battery_id() -> Vec<u8> {
    from_hex("A5 14 20 00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30")
        .unwrap()
        .into_iter()
        .chain(std::iter::repeat(0u8).take(10))
        .chain(std::iter::once(0x80u8))
        .chain(std::iter::repeat(0u8).take(28))
        .collect()
}

fn rx_history_empty() -> Vec<u8> {
    from_hex("A5 13 01 00 BB")
        .unwrap()
        .into_iter()
        .chain(std::iter::repeat(0u8).take(60))
        .collect()
}

fn hello_payload() -> Vec<u8> {
    from_hex("0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01").unwrap()
}

#[test]
fn crc8_matches_real_device_frames() {
    assert_eq!(crc8(&from_hex("A5 01 00").unwrap()), 0x9d);
    assert_eq!(crc8(&from_hex("A5 02 02 01 04").unwrap()), 0xed);
    assert_eq!(crc8(&from_hex("A5 04 01 01").unwrap()), 0x08);
    assert_eq!(crc8(&from_hex("A5 08 00").unwrap()), 0x20);
    assert_eq!(crc8(&from_hex("A5 03 04 01 00 07 00").unwrap()), 0x08);
    assert_eq!(crc8(&from_hex("A5 0A 01 01").unwrap()), 0x24);
    assert_eq!(crc8(&[]), 0);
}

#[test]
fn build_command_matches_real_device_frames() {
    assert_eq!(to_hex(&build_command(cmd::GET_BATTERY_INFO, &[])), "A501009D");
    assert_eq!(to_hex(&build_command(cmd::GET_CELL_STATUS, &[1, 4])), "A502020104ED");
    assert_eq!(to_hex(&build_command(cmd::GET_BATTERY_ID, &[1])), "A504010108");
}

#[test]
fn build_hello_layout() {
    let frame = build_hello(1_700_000_000, 8 * 3600);
    assert_eq!(frame.len(), OUTPUT_REPORT_SIZE);
    assert_eq!(frame[0], 0xa5);
    assert_eq!(frame[1], cmd::HELLO);
    assert_eq!(frame[2], 0x0d);
    let ts = 1_700_000_000u32 + 8 * 3600;
    assert_eq!(&frame[3..7], &ts.to_le_bytes());
    assert_eq!(&frame[7..16], b"xiaomi-pb");
    assert_eq!(frame[16], crc8_range(&frame, 0, 16));
    assert!(frame[17..].iter().all(|&b| b == 0));
}

#[test]
fn parse_single_frame_and_crc() {
    let (frames, remaining) = parse_frames(&rx_battery());
    assert_eq!(frames.len(), 1);
    assert_eq!(frames[0].cmd, resp::BATTERY_INFO);
    assert_eq!(frames[0].length, 0x12);
    assert!(frames[0].crc_ok);
    assert!(remaining.is_empty());
}

#[test]
fn parse_multiple_frames_in_one_report() {
    let mut combined = rx_cells();
    combined.extend_from_slice(&rx_history_empty());
    let (frames, _) = parse_frames(&combined);
    assert_eq!(frames.iter().map(|f| f.cmd).collect::<Vec<_>>(), vec![resp::CELL_STATUS, resp::HISTORY]);
}

#[test]
fn parse_detects_crc_error() {
    let mut bad = rx_battery();
    bad[21] = 0x00; // 破坏 CRC 字节
    let (frames, _) = parse_frames(&bad);
    assert!(!frames[0].crc_ok);
}

#[test]
fn parse_returns_remaining_for_incomplete_tail() {
    let (frames, remaining) = parse_frames(&from_hex("00 00 A5 11 12 00").unwrap());
    assert!(frames.is_empty());
    assert!(!remaining.is_empty());
}

#[test]
fn decode_hello_from_real_device() {
    let hello = decode_hello(&hello_payload()).unwrap();
    assert_eq!(hello.model_id, 10);
    assert_eq!(hello.device_model, "WPB0525S");
    assert_eq!(hello.device_name, "小米金沙江充电宝 超薄磁吸 5000 27W");
    assert_eq!(hello.sn, "00000/DEMO0000000001");
    assert_eq!(hello.charging_status.description, "空闲");
    assert_eq!(hello.extra, vec![0, 0, 0, 1]);
}

#[test]
fn decode_battery_info_from_real_device() {
    let (frames, _) = parse_frames(&rx_battery());
    let info = decode_battery_info(&frames[0].payload).unwrap();
    assert_eq!(info.status.description, "成功");
    assert_eq!(info.activate_status.description, "激活");
    assert_eq!(info.cycle_count, 0);
    assert_eq!(info.battery_health, 100);
    assert_eq!(info.battery_level, 100);
    assert_eq!(info.battery_temperature, 24);
    assert_eq!(info.battery_voltage, 4472);
    assert_eq!(info.battery_current, 265);
    assert_eq!(info.battery_current_signed, 265);
    assert_eq!(info.cell_count, 1);
    assert_eq!(info.history_error_count, 0);
    assert_eq!(info.charge_state.chg_state, 0);
    assert_eq!(info.charge_state.fault_type, 0);
}

#[test]
fn decode_battery_info_negative_values() {
    let payload = from_hex("00 01 05 00 64 00 40 00 00 00 00 21 50 F6 00 00 9C FF").unwrap();
    let info = decode_battery_info(&payload).unwrap();
    assert_eq!(info.cycle_count, 5);
    assert_eq!(info.charge_state.chg_state, 1); // 0x40 >> 6 = 1 → 充电
    assert_eq!(info.battery_temperature, -10);
    assert_eq!(info.battery_current, 0xff9c);
    assert_eq!(info.battery_current_signed, -100);
    assert_eq!(info.cell_count, 2); // 0x21 → 2 串 1 并
}

#[test]
fn decode_cell_status_from_real_device() {
    let (frames, _) = parse_frames(&rx_cells());
    let cells = decode_cell_status(&frames[0].payload).unwrap();
    assert_eq!(cells.status.description, "成功");
    assert_eq!(cells.cells.len(), 1);
    assert_eq!(cells.cells[0].index, 1);
    assert_eq!(cells.cells[0].temperature, 24);
    assert_eq!(cells.cells[0].voltage, 4472);
    assert_eq!(cells.cells[0].current, 264);
}

#[test]
fn decode_cell_status_multi_cells() {
    let payload = from_hex("00 18 78 11 08 01 F6 70 11 9C FF").unwrap();
    let cells = decode_cell_status(&payload).unwrap();
    assert_eq!(cells.cells.len(), 2);
    assert_eq!(cells.cells[1].index, 2);
    assert_eq!(cells.cells[1].temperature, -10);
    assert_eq!(cells.cells[1].voltage, 4464);
    assert_eq!(cells.cells[1].current, -100);
}

#[test]
fn decode_cell_status_offsets_index_by_request_start() {
    let payload = from_hex("00 18 78 11 08 01 F6 70 11 9C FF").unwrap();
    // 独立解码默认从 1 开始
    let default_cells = decode_cell_status(&payload).unwrap();
    assert_eq!(default_cells.cells.iter().map(|c| c.index).collect::<Vec<_>>(), vec![1, 2]);

    // 查询 2～3：响应里没有起始编号，按请求 start=2 加位置推算
    let from_two = decode_cell_status_from(&payload, 2).unwrap();
    assert_eq!(from_two.cells.iter().map(|c| c.index).collect::<Vec<_>>(), vec![2, 3]);
    assert_eq!(from_two.cells[0].voltage, 4472);

    // 查询 2～2：响应只有一条时编号也不是 1
    let single = decode_cell_status_from(&from_hex("00 F6 70 11 9C FF").unwrap(), 2).unwrap();
    assert_eq!(single.cells.len(), 1);
    assert_eq!(single.cells[0].index, 2);
}

#[test]
fn decode_battery_id_and_code_parsing() {
    let (frames, _) = parse_frames(&rx_battery_id());
    let id = decode_battery_id(&frames[0].payload).unwrap();
    assert_eq!(id.status.description, "成功");
    assert_eq!(id.cell_index, 1);
    assert_eq!(id.battery_id, "ATLNCDG9G-4HJQTEST0");

    let parsed = id.parsed.expect("应能解析电芯编码");
    assert_eq!(parsed.fixed.enterprise_code, "ATLN");
    assert_eq!(parsed.fixed.assembly_factory, "宁德新能源科技有限公司");
    assert_eq!(parsed.fixed.product_type, "单体电池");
    assert_eq!(parsed.fixed.battery_type, "钴酸锂电池");
    assert_eq!(parsed.fixed.production_date, "2026-09-16");
    assert_eq!(parsed.mi_code, "HJQ");
    assert_eq!(parsed.mi_code_info.project, "WPB0525S/WPB1026S");
    assert_eq!(parsed.mi_code_info.supplier, "ATL");
    assert_eq!(parsed.mi_code_info.cell_model, "436678N");
    assert_eq!(parsed.ladder_code, "无");
    assert_eq!(parsed.variable.raw, "TEST0");
}

#[test]
fn parse_battery_code_ladder_and_unknown_enterprise() {
    let parsed = parse_battery_code("XXXXCDG9G-R-HJQ12345");
    let info = parsed.info().expect("应能解析");
    assert_eq!(info.ladder_code, "-R");
    assert_eq!(info.fixed.assembly_factory, "--");
    assert_eq!(info.mi_code_info.cell_model, "--");

    assert_eq!(
        parse_battery_code("SHORT"),
        ParsedBatteryCode::Invalid { error: "编码长度不足".to_string(), raw: "SHORT".to_string() }
    );
}

#[test]
fn decode_history_empty() {
    let (frames, _) = parse_frames(&rx_history_empty());
    let history = decode_history(&frames[0].payload, "WPB0525S").unwrap();
    assert_eq!(history.status.description, "成功");
    assert!(history.records.is_empty());
    assert!(history.filtered.is_empty());
    assert!(history.complete);
    assert!(history.error.is_none());
}

fn history_record(ts: u32, cell_id: u8, state: u8, value: u16) -> Vec<u8> {
    let mut out = ts.to_le_bytes().to_vec();
    out.push(cell_id);
    out.push(state);
    out.extend_from_slice(&value.to_le_bytes());
    out
}

#[test]
fn decode_history_records() {
    // 3 条记录：电池2过压、充电高温(-5℃)、放电低温(-12℃)
    let mut payload = vec![0x00u8];
    payload.extend(history_record(1_700_000_000, 2, 0x01, 4500));
    payload.extend(history_record(1_700_000_100, 0, 0x40 | 3, 0xfffb));
    payload.extend(history_record(1_700_000_200, 0, 0x04, 0xfff4));

    let history = decode_history(&payload, "WPB0525S").unwrap();
    assert_eq!(history.records.len(), 3);

    let over_voltage = &history.records[0];
    assert_eq!(over_voltage.error_type.description, "电池2过压");
    assert_eq!(over_voltage.error_type.name_key.as_deref(), Some("exception_cell_over_voltage"));
    assert_eq!(over_voltage.value, 4500);
    assert_eq!(over_voltage.iso_time, "2023-11-14T22:13:20.000Z");
    assert_eq!(history.alerts, vec!["电池2过压".to_string()]);

    let high_temp = &history.records[1];
    assert_eq!(high_temp.charge_state.description, "充电");
    assert_eq!(high_temp.error_type.description, "充电高温");
    assert_eq!(high_temp.error_type.name_key.as_deref(), Some("exception_charge_high_temp"));
    assert_eq!(high_temp.value, -5);

    let low_temp = &history.records[2];
    assert_eq!(low_temp.charge_state.description, "放电");
    assert_eq!(low_temp.error_type.description, "放电低温");
    assert_eq!(low_temp.value, -12);
}

#[test]
fn decode_history_filters_dirty_records_for_wpb1007zx() {
    let payload = from_hex("00 00 00 00 00 01 01 00 00").unwrap();
    let normal = decode_history(&payload, "WPB0525S").unwrap();
    assert_eq!(normal.records.len(), 1);
    assert!(normal.filtered.is_empty());

    let filtered = decode_history(&payload, "WPB1007ZX").unwrap();
    assert!(filtered.records.is_empty());
    assert_eq!(filtered.filtered.len(), 1);
}

#[test]
fn decode_temp_model_from_payload() {
    let payload = from_hex("00 3C 00 EC FF 42 4A 4E 35 30 30 00").unwrap();
    let model = decode_cell_temp_model(&payload).unwrap();
    assert!(model.success);
    assert_eq!(model.high_temp_threshold, 60);
    assert_eq!(model.low_temp_threshold, -20);
    assert_eq!(model.temp_range, "-20℃~60℃");
    assert_eq!(model.battery_model, "BJN500");
}

#[test]
fn decoders_report_readable_length_errors() {
    let hello = decode_hello(&from_hex("0A 00").unwrap()).unwrap_err().to_string();
    assert!(hello.contains("Hello 响应数据长度不足"), "{hello}");

    let battery = decode_battery_info(&from_hex("00 01").unwrap()).unwrap_err().to_string();
    assert!(battery.contains("电池组信息数据长度不足"), "{battery}");

    let temp = decode_cell_temp_model(&from_hex("00 3C").unwrap()).unwrap_err().to_string();
    assert!(temp.contains("长度不足"), "{temp}");
}

#[test]
fn shared_real_device_vectors_match_expected_fields() {
    let raw = include_str!("../../../testdata/protocol-vectors.json");
    let vectors: serde_json::Value = serde_json::from_str(raw).unwrap();

    let hello = decode_hello(&from_hex(vectors["helloPayload"].as_str().unwrap()).unwrap()).unwrap();
    assert_eq!(hello.model_id, vectors["hello"]["modelId"].as_u64().unwrap() as u16);
    assert_eq!(hello.device_model, vectors["hello"]["deviceModel"].as_str().unwrap());
    assert_eq!(hello.device_name, vectors["hello"]["deviceName"].as_str().unwrap());
    assert_eq!(hello.sn, vectors["hello"]["sn"].as_str().unwrap());
    assert_eq!(hello.charging_status.description, vectors["hello"]["chargingStatus"].as_str().unwrap());

    let mut battery_rx = from_hex(vectors["rxBattery"].as_str().unwrap()).unwrap();
    battery_rx.extend(std::iter::repeat(0u8).take(vectors["rxBatteryPad"].as_u64().unwrap() as usize));
    let (frames, _) = parse_frames(&battery_rx);
    let battery = decode_battery_info(&frames[0].payload).unwrap();
    assert_eq!(battery.battery_level, vectors["battery"]["batteryLevel"].as_u64().unwrap() as u8);
    assert_eq!(battery.battery_voltage, vectors["battery"]["batteryVoltage"].as_u64().unwrap() as u16);
    assert_eq!(battery.cell_count, vectors["battery"]["cellCount"].as_u64().unwrap() as u16);

    let mut cells_rx = from_hex(vectors["rxCells"].as_str().unwrap()).unwrap();
    cells_rx.extend(std::iter::repeat(0u8).take(vectors["rxCellsPad"].as_u64().unwrap() as usize));
    let (frames, _) = parse_frames(&cells_rx);
    let cells = decode_cell_status(&frames[0].payload).unwrap();
    assert_eq!(cells.cells[0].voltage, 4472);
    assert_eq!(cells.cells[0].index, 1);

    let mut id_rx = from_hex(vectors["rxBatteryId"].as_str().unwrap()).unwrap();
    id_rx.extend(std::iter::repeat(0u8).take(10));
    id_rx.push(0x80);
    id_rx.extend(std::iter::repeat(0u8).take(28));
    let (frames, _) = parse_frames(&id_rx);
    let id = decode_battery_id(&frames[0].payload).unwrap();
    assert_eq!(id.battery_id, vectors["batteryId"]["batteryId"].as_str().unwrap());
    assert_eq!(
        id.parsed.unwrap().fixed.assembly_factory,
        vectors["batteryId"]["assemblyFactory"].as_str().unwrap()
    );

    let temp = decode_cell_temp_model(&from_hex(vectors["tempModelPayload"].as_str().unwrap()).unwrap()).unwrap();
    assert_eq!(temp.battery_model, vectors["tempModel"]["batteryModel"].as_str().unwrap());

    for item in vectors["crc"].as_array().unwrap() {
        assert_eq!(
            crc8(&from_hex(item["hex"].as_str().unwrap()).unwrap()),
            item["crc"].as_u64().unwrap() as u8
        );
    }
    for item in vectors["commands"].as_array().unwrap() {
        let payload = from_hex(item["payload"].as_str().unwrap()).unwrap();
        assert_eq!(
            to_hex(&build_command(item["cmd"].as_u64().unwrap() as u8, &payload)),
            item["hex"].as_str().unwrap()
        );
    }

    let offset = &vectors["cellStatusOffset"];
    let payload = from_hex(offset["payload"].as_str().unwrap()).unwrap();
    assert_eq!(
        decode_cell_status(&payload).unwrap().cells.iter().map(|c| c.index).collect::<Vec<_>>(),
        vec![1, 2]
    );
    assert_eq!(
        decode_cell_status_from(&payload, 2).unwrap().cells.iter().map(|c| c.index).collect::<Vec<_>>(),
        vec![2, 3]
    );
    let single = decode_cell_status_from(&from_hex(offset["singleStart2"].as_str().unwrap()).unwrap(), 2).unwrap();
    assert_eq!(single.cells[0].index, 2);

    let dirty = from_hex(vectors["wpb1007zxDirtyHistory"]["payload"].as_str().unwrap()).unwrap();
    assert_eq!(decode_history(&dirty, "WPB0525S").unwrap().records.len(), 1);
    assert_eq!(decode_history(&dirty, "WPB1007ZX").unwrap().filtered.len(), 1);
}
