#include "pty_bridge.h"

#include <errno.h>
#include <fcntl.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

#ifdef __APPLE__
#include <libproc.h>
#include <util.h>
#else
#include <pty.h>
#endif

static void reset_child_signals(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = SIG_DFL;
    sigemptyset(&sa.sa_mask);

    int signals[] = {SIGINT, SIGQUIT, SIGTERM, SIGPIPE, SIGTSTP, SIGTTIN, SIGTTOU, SIGCHLD};
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); ++i) {
        sigaction(signals[i], &sa, NULL);
    }

    sigset_t empty_mask;
    sigemptyset(&empty_mask);
    sigprocmask(SIG_SETMASK, &empty_mask, NULL);
}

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
) {
    if (!executable || !argv || !envp || !out_master_fd || !out_pid) {
        if (out_errno) *out_errno = EINVAL;
        return -1;
    }

    *out_master_fd = -1;
    *out_pid = -1;
    if (out_errno) *out_errno = 0;

    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_col = cols > 0 ? cols : 80;
    ws.ws_row = rows > 0 ? rows : 24;

    int master_fd = -1;
    int slave_fd = -1;
    if (openpty(&master_fd, &slave_fd, NULL, NULL, &ws) != 0) {
        if (out_errno) *out_errno = errno;
        return -1;
    }

    // Ensure parent master FD does not leak into future child processes.
    int flags = fcntl(master_fd, F_GETFD);
    if (flags >= 0) {
        fcntl(master_fd, F_SETFD, flags | FD_CLOEXEC);
    }

    // Configure sane UTF-8 / interactive termios flags on the slave PTY before fork.
    struct termios tio;
    if (tcgetattr(slave_fd, &tio) == 0) {
#ifdef IUTF8
        tio.c_iflag |= IUTF8;
#endif
        tio.c_lflag |= (ICANON | ECHO | ISIG);
        tcsetattr(slave_fd, TCSANOW, &tio);
    }

    pid_t pid = fork();
    if (pid < 0) {
        int saved = errno;
        close(master_fd);
        close(slave_fd);
        if (out_errno) *out_errno = saved;
        return -1;
    }

    if (pid == 0) {
        // Child process: only async-signal-safe POSIX calls until execve.
        close(master_fd);

        if (setsid() < 0) {
            _exit(125);
        }

#ifdef TIOCSCTTY
        if (ioctl(slave_fd, TIOCSCTTY, 0) < 0) {
            _exit(125);
        }
#endif

        dup2(slave_fd, STDIN_FILENO);
        dup2(slave_fd, STDOUT_FILENO);
        dup2(slave_fd, STDERR_FILENO);

        if (slave_fd > STDERR_FILENO) {
            close(slave_fd);
        }

        reset_child_signals();

        if (cwd != NULL && cwd[0] != '\0') {
            if (chdir(cwd) != 0) {
                _exit(126);
            }
        }

        execve(executable, (char *const *)argv, (char *const *)envp);
        _exit(127);
    }

    // Parent process.
    close(slave_fd);
    *out_master_fd = master_fd;
    *out_pid = pid;
    return 0;
}

int tcosmos_resize_pty(int master_fd, uint16_t cols, uint16_t rows) {
    if (master_fd < 0) {
        errno = EBADF;
        return -1;
    }
    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_col = cols > 0 ? cols : 80;
    ws.ws_row = rows > 0 ? rows : 24;
    return ioctl(master_fd, TIOCSWINSZ, &ws);
}

int tcosmos_wait_pid(pid_t pid, int *out_exit_code, int *out_signal) {
    if (pid <= 0) {
        errno = EINVAL;
        return -1;
    }
    int status = 0;
    pid_t rc = -1;
    do {
        rc = waitpid(pid, &status, 0);
    } while (rc < 0 && errno == EINTR);

    if (rc < 0) {
        return -1;
    }

    if (WIFEXITED(status)) {
        if (out_exit_code) *out_exit_code = WEXITSTATUS(status);
        if (out_signal) *out_signal = 0;
    } else if (WIFSIGNALED(status)) {
        if (out_exit_code) *out_exit_code = 128 + WTERMSIG(status);
        if (out_signal) *out_signal = WTERMSIG(status);
    } else {
        if (out_exit_code) *out_exit_code = -1;
        if (out_signal) *out_signal = 0;
    }
    return 0;
}

int tcosmos_signal_pty(int master_fd, pid_t pid, int sig) {
    int result = -1;
    if (master_fd >= 0) {
        pid_t fg_pgid = tcgetpgrp(master_fd);
        if (fg_pgid > 0) {
            if (kill(-fg_pgid, sig) == 0) {
                result = 0;
            }
        }
    }
    if (pid > 0) {
        if (kill(-pid, sig) == 0) {
            result = 0;
        }
        if (kill(pid, sig) == 0) {
            result = 0;
        }
    }
    return result;
}

int tcosmos_proc_cwd(pid_t pid, char *buf, size_t buf_len) {
    if (pid <= 0 || !buf || buf_len == 0) {
        return -1;
    }
    buf[0] = '\0';
#ifdef __APPLE__
    struct proc_vnodepathinfo vpi;
    memset(&vpi, 0, sizeof(vpi));
    int bytes = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vpi, (int)sizeof(vpi));
    if (bytes <= 0) {
        return -1;
    }
    if (vpi.pvi_cdir.vip_path[0] == '\0') {
        return -1;
    }
    strncpy(buf, vpi.pvi_cdir.vip_path, buf_len - 1);
    buf[buf_len - 1] = '\0';
    return 0;
#else
    (void)pid;
    return -1;
#endif
}

int tcosmos_current_user_info(
    char *home_buf,
    size_t home_len,
    char *shell_buf,
    size_t shell_len,
    char *user_buf,
    size_t user_len
) {
    struct passwd *pw = getpwuid(getuid());
    if (!pw) {
        return -1;
    }
    if (home_buf && home_len > 0) {
        strncpy(home_buf, pw->pw_dir ? pw->pw_dir : "", home_len - 1);
        home_buf[home_len - 1] = '\0';
    }
    if (shell_buf && shell_len > 0) {
        strncpy(shell_buf, pw->pw_shell ? pw->pw_shell : "/bin/zsh", shell_len - 1);
        shell_buf[shell_len - 1] = '\0';
    }
    if (user_buf && user_len > 0) {
        strncpy(user_buf, pw->pw_name ? pw->pw_name : "", user_len - 1);
        user_buf[user_len - 1] = '\0';
    }
    return 0;
}
