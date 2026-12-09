/*
 *
    uniqueId                INTEGER PRIMARY KEY CHECK (uniqueId = 1),
    defaultCompleteWithLast INTEGER NOT NULL DEFAULT 0
                                    CHECK (defaultCompleteWithLast IN (0, 1)),
    timeZone                TEXT NOT NULL DEFAULT 'UTC'
                                    CHECK (length(trim(timeZone)) > 0)
*/

use crate::db::FromRow;

#[derive(Debug)]
pub struct AppConfig {
    pub default_complete_with_last: bool,
    pub time_zone: chrono_tz::Tz,
}

impl FromRow for AppConfig {
    fn from_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        let default_complete_with_last: bool = row.get("defaultCompleteWithLast")?;
        let time_zone: String = row.get("timeZone")?;
        Ok(AppConfig {
            default_complete_with_last,
            time_zone: time_zone.parse().map_err(|e| {
                rusqlite::Error::FromSqlConversionFailure(
                    1,
                    rusqlite::types::Type::Text,
                    Box::new(e),
                )
            })?,
        })
    }
}
