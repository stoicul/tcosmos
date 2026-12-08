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
#include <arpa/inet.h>
#include <libproc.h>
#include <sys/proc_info.h>
#include <sys/sysctl.h>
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

int tcosmos_pty_foreground_process(
    int master_fd,
    pid_t shell_pid,
    pid_t *out_fg_pid,
    char *name_buf,
    size_t name_len,
    char *cmdline_buf,
    size_t cmdline_len
) {
    if (name_buf && name_len > 0) name_buf[0] = '\0';
    if (cmdline_buf && cmdline_len > 0) cmdline_buf[0] = '\0';
    if (out_fg_pid) *out_fg_pid = -1;

#ifdef __APPLE__
    pid_t target_pid = -1;
    pid_t fg_pgid = (master_fd >= 0) ? tcgetpgrp(master_fd) : -1;

    if (fg_pgid > 0 && fg_pgid != shell_pid) {
        pid_t pgrp_pids[64];
        int bytes = proc_listpids(PROC_PGRP_ONLY, (uint32_t)fg_pgid, pgrp_pids, (int)sizeof(pgrp_pids));
        int count = bytes > 0 ? bytes / (int)sizeof(pid_t) : 0;
        for (int i = 0; i < count; ++i) {
            if (pgrp_pids[i] > 0 && pgrp_pids[i] != shell_pid) {
                if (pgrp_pids[i] > target_pid) {
                    target_pid = pgrp_pids[i];
                }
            }
        }
        if (target_pid <= 0) {
            target_pid = fg_pgid;
        }
    } else if (shell_pid > 0) {
        // Also check direct child processes (e.g., backgrounded server inside the shell).
        pid_t child_pids[32];
        int bytes = proc_listchildpids(shell_pid, child_pids, (int)sizeof(child_pids));
        int count = bytes > 0 ? bytes / (int)sizeof(pid_t) : 0;
        for (int i = 0; i < count; ++i) {
            if (child_pids[i] > 0 && child_pids[i] > target_pid) {
                target_pid = child_pids[i];
            }
        }
        if (target_pid <= 0) {
            target_pid = shell_pid;
        }
    }

    if (target_pid <= 0) {
        return -1;
    }
    if (out_fg_pid) {
        *out_fg_pid = target_pid;
    }

    if (name_buf && name_len > 0) {
        int rc = proc_name(target_pid, name_buf, (uint32_t)name_len);
        if (rc <= 0 || name_buf[0] == '\0') {
            char path_buf[PROC_PIDPATHINFO_MAXSIZE];
            if (proc_pidpath(target_pid, path_buf, sizeof(path_buf)) > 0) {
                const char *slash = strrchr(path_buf, '/');
                const char *base = slash ? (slash + 1) : path_buf;
                strncpy(name_buf, base, name_len - 1);
                name_buf[name_len - 1] = '\0';
            }
        }
    }

    if (cmdline_buf && cmdline_len > 1) {
        int mib[3] = { CTL_KERN, KERN_PROCARGS2, target_pid };
        size_t arg_buf_size = 0;
        if (sysctl(mib, 3, NULL, &arg_buf_size, NULL, 0) == 0 && arg_buf_size > sizeof(int) && arg_buf_size <= 65536) {
            char *arg_buf = (char *)malloc(arg_buf_size);
            if (arg_buf) {
                if (sysctl(mib, 3, arg_buf, &arg_buf_size, NULL, 0) == 0 && arg_buf_size > sizeof(int)) {
                    int nargs = 0;
                    memcpy(&nargs, arg_buf, sizeof(int));
                    char *cursor = arg_buf + sizeof(int);
                    char *end = arg_buf + arg_buf_size;

                    // Skip exec_path and trailing NUL padding.
                    while (cursor < end && *cursor != '\0') cursor++;
                    while (cursor < end && *cursor == '\0') cursor++;

                    size_t out_pos = 0;
                    for (int a = 0; a < nargs && cursor < end && out_pos + 2 < cmdline_len; ++a) {
                        size_t len = strnlen(cursor, (size_t)(end - cursor));
                        if (len == 0) break;
                        if (a > 0 && out_pos + 1 < cmdline_len) {
                            cmdline_buf[out_pos++] = ' ';
                        }
                        size_t copy_len = len;
                        if (out_pos + copy_len >= cmdline_len) {
                            copy_len = cmdline_len - out_pos - 1;
                        }
                        memcpy(cmdline_buf + out_pos, cursor, copy_len);
                        out_pos += copy_len;
                        cursor += len + 1;
                    }
                    cmdline_buf[out_pos] = '\0';
                }
                free(arg_buf);
            }
        }
    }
    return 0;
#else
    (void)master_fd;
    (void)shell_pid;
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

#ifdef __APPLE__
static void collect_pid_tree(pid_t root_pid, pid_t *pids, size_t max_pids, size_t *count) {
    if (root_pid <= 0 || !pids || !count || *count >= max_pids) {
        return;
    }
    pids[(*count)++] = root_pid;

    size_t head = *count - 1;
    while (head < *count && *count < max_pids) {
        pid_t current = pids[head++];
        pid_t children[64];
        int bytes = proc_listchildpids(current, children, (int)sizeof(children));
        int n = bytes > 0 ? bytes / (int)sizeof(pid_t) : 0;
        for (int i = 0; i < n && *count < max_pids; ++i) {
            pid_t child = children[i];
            if (child <= 0) continue;
            int seen = 0;
            for (size_t j = 0; j < *count; ++j) {
                if (pids[j] == child) {
                    seen = 1;
                    break;
                }
            }
            if (!seen) {
                pids[(*count)++] = child;
            }
        }
    }
}
#endif

int tcosmos_pty_listening_ports(
    pid_t shell_pid,
    uint16_t *out_ports,
    size_t max_ports,
    size_t *out_count
) {
    if (out_count) *out_count = 0;
    if (shell_pid <= 0 || !out_ports || max_ports == 0 || !out_count) {
        return -1;
    }

#ifdef __APPLE__
    pid_t tree[64];
    size_t tree_count = 0;
    collect_pid_tree(shell_pid, tree, 64, &tree_count);

    size_t found = 0;
    for (size_t p = 0; p < tree_count && found < max_ports; ++p) {
        pid_t pid = tree[p];
        int buf_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
        if (buf_bytes <= 0) continue;

        struct proc_fdinfo *fds = (struct proc_fdinfo *)malloc((size_t)buf_bytes);
        if (!fds) continue;

        int actual_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, buf_bytes);
        int fd_count = actual_bytes > 0 ? actual_bytes / (int)sizeof(struct proc_fdinfo) : 0;
        for (int i = 0; i < fd_count && found < max_ports; ++i) {
            if (fds[i].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
            struct socket_fdinfo sfd;
            memset(&sfd, 0, sizeof(sfd));
            int sbytes = proc_pidfdinfo(
                pid,
                fds[i].proc_fd,
                PROC_PIDFDSOCKETINFO,
                &sfd,
                (int)sizeof(sfd)
            );
            if (sbytes != (int)sizeof(sfd)) continue;
            if (sfd.psi.soi_kind != SOCKINFO_TCP) continue;
            if (sfd.psi.soi_proto.pri_tcp.tcpsi_state != TSI_S_LISTEN) continue;

            uint16_t port = ntohs((uint16_t)sfd.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport);
            if (port == 0) continue;

            int duplicate = 0;
            for (size_t k = 0; k < found; ++k) {
                if (out_ports[k] == port) {
                    duplicate = 1;
                    break;
                }
            }
            if (!duplicate) {
                out_ports[found++] = port;
            }
        }
        free(fds);
    }

    // Sort ports ascending.
    for (size_t i = 0; i < found; ++i) {
        for (size_t j = i + 1; j < found; ++j) {
            if (out_ports[j] < out_ports[i]) {
                uint16_t tmp = out_ports[i];
                out_ports[i] = out_ports[j];
                out_ports[j] = tmp;
            }
        }
    }

    *out_count = found;
    return 0;
#else
    (void)shell_pid;
    (void)out_ports;
    (void)max_ports;
    return -1;
#endif
}
