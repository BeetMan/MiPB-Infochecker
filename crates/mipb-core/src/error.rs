//! 统一的错误类型：跨 FFI 传递时只需要消息文本，但重试逻辑需要区分「主动取消」。

use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorKind {
    Other,
    /// 请求被主动取消（设备拔出、断开连接、释放客户端），不触发重试
    Aborted,
}

#[derive(Debug, Clone)]
pub struct Error {
    pub kind: ErrorKind,
    pub message: String,
}

impl Error {
    pub fn other(message: impl Into<String>) -> Self {
        Self { kind: ErrorKind::Other, message: message.into() }
    }

    pub fn aborted(message: impl Into<String>) -> Self {
        Self { kind: ErrorKind::Aborted, message: message.into() }
    }

    pub fn is_aborted(&self) -> bool {
        self.kind == ErrorKind::Aborted
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Error {}

impl From<std::io::Error> for Error {
    fn from(value: std::io::Error) -> Self {
        Error::other(value.to_string())
    }
}

pub type Result<T> = std::result::Result<T, Error>;
