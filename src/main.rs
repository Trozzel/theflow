use tf_scratch::db::sqlite_db::Db;
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args_os()
        .nth(1)
        .ok_or("usage: tf-scratch DATABASE")?;
    let db = Db::connect(path)?;
    println!("Timezone: {}", db.config().time_zone);
    Ok(())
}
