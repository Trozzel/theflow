use std::error::Error;
use std::fmt;

#[derive(Debug, Clone)]
pub struct TypeError {
    pub tf_type: String,
    pub message: String,
}

impl fmt::Display for TypeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "type: {}; {}", self.tf_type, self.message)
    }
}

impl Error for TypeError {}
