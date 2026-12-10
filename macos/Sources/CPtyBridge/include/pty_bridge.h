#ifndef TCOSMOS_PTY_BRIDGE_H
#define TCOSMOS_PTY_BRIDGE_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Spawns `executable` inside a fresh POSIX pseudoterminal (openpty + setsid + TIOCSCTTY + execve).
/// Returns 0 on success, or -1 on error with `out_errno` populated.
int tcosmos_spawn_pty(
    const char *executable,
    const char *const *argv,
    const char *const *envp,
    const char *cwd,
    uint16_t cols,
    uint16_t rows,
    int *out_master_fd,
    pid_t *out_pid,
    int *out_errno
);

/// Updates the pseudoterminal window size (`TIOCSWINSZ`). Returns 0 on success.
int tcosmos_resize_pty(int master_fd, uint16_t cols, uint16_t rows);

/// Waits for `pid` to exit (blocking). Returns 0 on success, -1 on error.
int tcosmos_wait_pid(pid_t pid, int *out_exit_code, int *out_signal);

/// Sends `sig` to the foreground process group (if available) and child process group.
int tcosmos_signal_pty(int master_fd, pid_t pid, int sig);

/// Queries the live current working directory of `pid` on macOS via libproc (`PROC_PIDVNODEPATHINFO`).
/// Returns 0 on success, -1 if unavailable.
int tcosmos_proc_cwd(pid_t pid, char *buf, size_t buf_len);

/// Queries the foreground process name and command line for a PTY session.
/// Uses `tcgetpgrp(master_fd)` + `libproc` + `KERN_PROCARGS2`.
/// Returns 0 on success, or -1 if unavailable.
int tcosmos_pty_foreground_process(
    int master_fd,
    pid_t shell_pid,
    pid_t *out_fg_pid,
    char *name_buf,
    size_t name_len,
    char *cmdline_buf,
    size_t cmdline_len
);

/// Inspects listening TCP sockets across `shell_pid` and its descendant processes via libproc.
/// Writes unique sorted port numbers (host byte order) into `out_ports`. Returns 0 on success.
int tcosmos_pty_listening_ports(
    pid_t shell_pid,
    uint16_t *out_ports,
    size_t max_ports,
    size_t *out_count
);

#define TCOSMOS_MAX_SUBPROCESSES 32
#define TCOSMOS_MAX_SUBPROC_PORTS 8

typedef struct {
    pid_t pid;
    pid_t ppid;
    uint32_t depth;
    uint64_t start_time_sec;
    uint64_t resident_bytes;
    uint64_t cpu_time_ns;
    uint8_t is_foreground;
    uint8_t state;
    uint8_t stdout_is_pipe;
    uint8_t stderr_is_pipe;
    uint16_t port_count;
    uint16_t ports[TCOSMOS_MAX_SUBPROC_PORTS];
    char name[128];
    char cmdline[1024];
    char cwd[1024];
    char stdout_path[1024];
    char stderr_path[1024];
} tcosmos_subprocess_info;

/// Collects active descendant processes under `shell_pid` (excluding `shell_pid` itself).
/// Returns 0 on success with `*out_count` populated, or -1 on invalid arguments.
int tcosmos_pty_subprocesses(
    int master_fd,
    pid_t shell_pid,
    tcosmos_subprocess_info *out_items,
    size_t max_items,
    size_t *out_count
);

/// Looks up the current user's login shell and home directory via `getpwuid(getuid())`.
/// Returns 0 on success, -1 on error.
int tcosmos_current_user_info(
    char *home_buf,
    size_t home_len,
    char *shell_buf,
    size_t shell_len,
    char *user_buf,
    size_t user_len
);

#ifdef __cplusplus
}
#endif

#endif /* TCOSMOS_PTY_BRIDGE_H */
