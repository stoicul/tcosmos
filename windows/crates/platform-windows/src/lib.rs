pub mod quoting;

#[cfg(windows)]
pub mod conpty;
#[cfg(windows)]
pub mod discovery;
#[cfg(windows)]
pub mod env_win32;
#[cfg(windows)]
pub mod process_cwd;
#[cfg(windows)]
pub mod raii;
#[cfg(windows)]
pub mod subprocesses;

#[cfg(windows)]
pub use conpty::WindowsPtyBackend;
#[cfg(windows)]
pub use discovery::discover_windows_shells;
#[cfg(windows)]
pub use env_win32::{
    build_minimal_environment, capture_fresh_login_environment, capture_inherited_environment,
    get_system_directory, get_user_home_directory, get_windows_directory, query_windows_version,
    validate_directory_bounded,
};
#[cfg(windows)]
pub use process_cwd::query_process_cwd;
#[cfg(windows)]
pub use subprocesses::{query_process_subprocesses, terminate_subprocess_pid};
