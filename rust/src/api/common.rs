use std::fs::create_dir_all;
use std::path::Path;
use std::sync::OnceLock;

use anyhow::Context;
use log::LevelFilter;
use log4rs::append::file::FileAppender;
use log4rs::config::{Appender, Config, Root};
use log4rs::encode::pattern::PatternEncoder;
use segul_core::helper::utils;

const LOG_FILE: &str = "segul";

static LOGGER_INITIALIZED: OnceLock<()> = OnceLock::new();

pub fn init_logger(log_dir: String) -> anyhow::Result<()> {
    if LOGGER_INITIALIZED.get().is_some() {
        return Ok(());
    }

    let current_date = chrono::Local::now().format("%Y-%m-%d").to_string();
    let file = format!("{}_{}.log", LOG_FILE, current_date);
    let log_path = Path::new(&log_dir).join(file);
    init_file_logger(&log_path)?;
    let _ = LOGGER_INITIALIZED.set(());
    Ok(())
}

fn init_file_logger(file_path: &Path) -> anyhow::Result<()> {
    if let Some(dir) = file_path.parent() {
        create_dir_all(dir)
            .with_context(|| format!("Failed to create log directory {}", dir.display()))?;
    }
    let target = file_path.with_extension("log");
    let tofile = FileAppender::builder()
        .encoder(Box::new(PatternEncoder::new(
            "{d(%Y-%m-%d %H:%M:%S %Z)} - {l} - {m}\n",
        )))
        .build(&target)
        .with_context(|| format!("Failed to open log file {}", target.display()))?;

    let config = Config::builder()
        .appender(Appender::builder().build("logfile", Box::new(tofile)))
        .build(Root::builder().appender("logfile").build(LevelFilter::Info))
        .context("Failed to build log configuration")?;

    match log4rs::init_config(config) {
        Ok(_) => Ok(()),
        // Hot restart or another initializer already registered the global logger.
        Err(err) if err.to_string().contains("attempted to set a logger") => Ok(()),
        Err(err) => Err(err).context("Failed to initialize log configuration"),
    }
}

pub fn get_api_version() -> String {
    utils::get_crate_version()
}

/// Bytes free for the user on the drive that holds `path`, or `None` when
/// the drive cannot be read.
pub fn get_available_space(path: String) -> Option<i64> {
    fs4::available_space(Path::new(&path))
        .ok()
        .and_then(|bytes| i64::try_from(bytes).ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn init_logger_is_idempotent() {
        let dir = std::env::temp_dir().join("segui-common-logger-test");
        let dir_str = dir.to_string_lossy().into_owned();
        init_logger(dir_str.clone()).expect("first logger init should succeed");
        init_logger(dir_str).expect("repeated logger init should be a no-op");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
