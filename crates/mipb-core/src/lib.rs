//! mipb-core：小米充电宝（HID 数据传输模式）协议核心。
//!
//! 结构与 TypeScript 版 `packages/protocol` 一一对应：
//! `frame`（编解码/CRC8）、`decoders`（各响应解析）、`faults`（故障字典）、
//! `battery_code`（电芯编码）、`client`（请求应答/重试/保活/历史分页）。
//!
//! 本 crate 不依赖任何平台库，可直接编译为 cdylib/staticlib 给 Flutter FFI 使用。

pub mod battery_code;
pub mod client;
pub mod constants;
pub mod data;
pub mod decoders;
pub mod error;
pub mod faults;
pub mod frame;
pub mod json;
pub mod types;

pub use battery_code::{parse_battery_code, ParsedBatteryCode};
pub use client::{
    Client, ClientOptions, Direction, FrameEvent, ReadAllOptions, RequestOptions, TempModelMode, Transport,
};
pub use constants::{cmd, resp, response_for, timeouts};
pub use data::{find_model, maps, models, public_models};
pub use decoders::{
    decode_battery_id, decode_battery_info, decode_cell_status, decode_cell_status_from, decode_cell_temp_model,
    decode_hello, decode_history,
};
pub use error::{Error, ErrorKind, Result};
pub use frame::{
    build_command, build_hello, build_request_frame, check_command_payload, check_output_report, crc8, from_hex,
    pad_report, parse_frame, parse_frames, read_c_string, to_ascii, to_hex, unix_to_iso8601,
};
pub use json::{all_models_json, public_models_json, snapshot_to_json};
pub use types::*;
