use std::{io, path::PathBuf};

const SQL_QUERIES_PATH: &str = "db/queries/";

fn main() -> io::Result<()> {
    let queries_path = PathBuf::from(format!(
        "{}{}{}",
        env!("CARGO_MANIFEST_DIR"),
        std::path::MAIN_SEPARATOR,
        SQL_QUERIES_PATH
    ));
    println!("Queries path: {queries_path:?}");
    let mut generated = String::new();
    for entry in queries_path.read_dir()?.flatten() {
        if entry
            .path()
            .extension()
            .filter(|&file| file == "sql")
            .is_some()
        {
            let upper_fname = entry
                .path()
                .file_stem()
                .map(|stem| stem.to_string_lossy().to_uppercase());
            if let Some(query_name) = upper_fname {
                let file_name = entry.file_name().to_string_lossy().into_owned();
                generated.push_str(&format!(
                    "pub(super) const {query_name}: &str = include_str!(concat!(
    env!(\"CARGO_MANIFEST_DIR\"),
    \"/db/queries/{file_name}\"
));\n\n"
                ));
            }
        }
    }

    let out_dir = PathBuf::from(std::env::var_os("OUT_DIR").expect("Cargo sets OUT_DIR"));
    std::fs::write(out_dir.join("raw_queries.rs"), generated)?;

    println!("cargo::warning=SQL build script ran");
    println!("cargo::rerun-if-changed=db/queries");

    Ok(())
}
