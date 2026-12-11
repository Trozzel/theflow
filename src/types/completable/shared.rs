use std::error::Error;
use std::str::FromStr;

// COMPLETION APPROACH: Parallel or Sequential
//================================================================================================//
#[derive(Debug, PartialEq, serde::Deserialize)]
pub enum CompletionApproach {
    Parallel,
    Sequential,
}
impl ToString for CompletionApproach {
    fn to_string(&self) -> String {
        match self {
            Self::Parallel => String::from("Parallel"),
            Self::Sequential => String::from("Sequential"),
        }
    }
}

impl FromStr for CompletionApproach {
    type Err = Box<dyn Error + 'static>;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "Parallel" => Ok(Self::Parallel),
            "Sequential" => Ok(Self::Sequential),
            other => Err(Box::new(std::io::Error::other(format!(
                "{other} is invalid; CompletionApproach must be 'Parallel' or 'Sequential'"
            )))),
        }
    }
}

impl TryFrom<String> for CompletionApproach {
    type Error = Box<dyn Error + 'static>;
    fn try_from(value: String) -> Result<Self, Self::Error> {
        value.parse()
    }
}

// STATUS: Active, Dropped or Completed
//================================================================================================//
#[derive(Debug)]
pub enum Status {
    Active,
    Dropped,
    Completed,
}

impl ToString for Status {
    fn to_string(&self) -> String {
        match self {
            Self::Active => String::from("Active"),
            Self::Dropped => String::from("Dropped"),
            Self::Completed => String::from("Completed"),
        }
    }
}

impl FromStr for Status {
    type Err = Box<dyn Error + 'static>;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "Active" => Ok(Self::Active),
            "Dropped" => Ok(Self::Dropped),
            "Completed" => Ok(Self::Completed),
            other => Err(Box::new(std::io::Error::other(format!(
                "{other} is invalid status; must be 'Active', 'Dropped', or 'Completed'"
            )))),
        }
    }
}
