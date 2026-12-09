use std::error::Error;
use std::fmt;

#[derive(Debug, Clone)]
pub struct SqliteError {
    pub message: String,
    pub file: &'static str,
    pub line: u32,
}

impl Error for SqliteError {}

impl fmt::Display for SqliteError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}; {}:{}", self.message, self.file, self.line)
    }
}
