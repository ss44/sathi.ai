// Linux only. No shell, user-supplied switches, or host execution fallback.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/capability.h>
#include <linux/filter.h>
#include <linux/magic.h>
#include <linux/openat2.h>
#include <linux/seccomp.h>
#include <linux/securebits.h>
#include <poll.h>
#include <sched.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/vfs.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define CHECK(expr) do { if ((expr) < 0) { perror(#expr); _exit(125); } } while (0)
#define LIMIT 8192

static void write_map(const char *path, const char *value) {
    int fd = open(path, O_WRONLY);
    CHECK(fd);
    if (write(fd, value, strlen(value)) != (ssize_t)strlen(value)) _exit(125);
    CHECK(close(fd));
}

static void limit(int resource, unsigned long n) {
    CHECK(setrlimit(resource, &(struct rlimit){n, n}));
}

// Static BusyBox needs no sockets, process creation, IPC, or mount syscalls.
#define ALLOW(name) BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, SYS_##name, 0, 1), \
                    BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_ALLOW)
static void restrict_syscalls(void) {
    struct sock_filter rules[] = {
        BPF_STMT(BPF_LD|BPF_W|BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, AUDIT_ARCH_X86_64, 1, 0),
        BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD|BPF_W|BPF_ABS, offsetof(struct seccomp_data, nr)),
        ALLOW(execve), ALLOW(read), ALLOW(write), ALLOW(writev), ALLOW(dup2), ALLOW(close),
        ALLOW(openat), ALLOW(newfstatat), ALLOW(fstat), ALLOW(statx),
        ALLOW(getdents64), ALLOW(lseek), ALLOW(readlink), ALLOW(readlinkat),
        ALLOW(brk), ALLOW(mmap), ALLOW(munmap), ALLOW(mprotect), ALLOW(mremap),
        ALLOW(arch_prctl), ALLOW(set_tid_address), ALLOW(set_robust_list),
        ALLOW(rseq), ALLOW(getrandom), ALLOW(prlimit64), ALLOW(futex),
        ALLOW(rt_sigaction), ALLOW(rt_sigprocmask), ALLOW(rt_sigreturn),
        ALLOW(getuid), ALLOW(geteuid), ALLOW(getgid), ALLOW(getegid),
        ALLOW(getcwd), ALLOW(chdir), ALLOW(clock_gettime), ALLOW(getpid),
        ALLOW(exit), ALLOW(exit_group),
        BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_ERRNO|EPERM)
    };
    struct sock_fprog program = {sizeof rules / sizeof *rules, rules};
    CHECK(prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program));
}

static const char *selected_path;

static void sandbox(int folder, char **args, pid_t supervisor) {
    char uid[64], gid[64], source[64];
    snprintf(uid, sizeof uid, "0 %u 1", getuid());
    snprintf(gid, sizeof gid, "0 %u 1", getgid());

    CHECK(prctl(PR_SET_PDEATHSIG, SIGKILL));
    if (getppid() != supervisor) _exit(125);
    CHECK(prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0));
    CHECK(unshare(CLONE_NEWUSER));
    write_map("/proc/self/setgroups", "deny");
    write_map("/proc/self/uid_map", uid);
    write_map("/proc/self/gid_map", gid);
    CHECK(unshare(CLONE_NEWNS | CLONE_NEWNET | CLONE_NEWIPC | CLONE_NEWUTS));
    CHECK(mount(NULL, "/", NULL, MS_PRIVATE|MS_REC, NULL));
    // A bind source must belong to this mount namespace. Revalidate before
    // covering /tmp, then keep this second descriptor through the bind.
    if (folder >= 0) {
        struct open_how how = {.flags=O_PATH|O_DIRECTORY, .resolve=RESOLVE_NO_SYMLINKS};
        int local = syscall(SYS_openat2, AT_FDCWD, selected_path, &how, sizeof how);
        struct stat before, after;
        CHECK(fstat(folder, &before));
        CHECK(fstat(local, &after));
        if (before.st_dev != after.st_dev || before.st_ino != after.st_ino) _exit(125);
        snprintf(source, sizeof source, "/proc/self/fd/%d", local);
    }
    unsigned long safe = MS_NOSUID|MS_NODEV;
    CHECK(mount("tmpfs", "/tmp", "tmpfs", safe, "size=4m,nr_inodes=32"));
    CHECK(chdir("/tmp"));
    CHECK(mkdir("folder", 0755));
    CHECK(mkdir("tmp", 0700));
    CHECK(mount("tmpfs", "tmp", "tmpfs", safe|MS_NOEXEC, "size=1m,nr_inodes=128"));
    // Non-recursive bind excludes nested mounts. The descriptor pins the approved inode.
    if (folder >= 0) {
        CHECK(mount(source, "folder", NULL, MS_BIND, NULL));
        CHECK(mount(NULL, "folder", NULL, MS_BIND|MS_REMOUNT|MS_RDONLY|MS_NOEXEC|safe, NULL));
    }
    CHECK(close(open("busybox", O_CREAT|O_EXCL|O_WRONLY, 0700)));
    CHECK(mount("/usr/bin/busybox", "busybox", NULL, MS_BIND, NULL));
    CHECK(mount(NULL, "busybox", NULL, MS_BIND|MS_REMOUNT|MS_RDONLY|safe, NULL));
    CHECK(mount(NULL, ".", NULL, MS_REMOUNT|MS_RDONLY|safe, NULL));
    CHECK(chroot("."));
    CHECK(chdir("/folder"));
    CHECK(close_range(3, ~0U, 0));
    CHECK(close(0));
    struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct caps[2] = {0};
    CHECK(prctl(PR_SET_SECUREBITS, SECBIT_NOROOT | SECBIT_NOROOT_LOCKED));
    CHECK(syscall(SYS_capset, &header, caps));
    CHECK(prctl(PR_SET_PDEATHSIG, SIGKILL));
    if (getppid() != supervisor) _exit(125);
    limit(RLIMIT_AS, 64*1024*1024);
    limit(RLIMIT_CPU, 5);
    limit(RLIMIT_FSIZE, 1024*1024);
    limit(RLIMIT_NOFILE, 64);
    limit(RLIMIT_CORE, 0);
    restrict_syscalls();
    char *env[] = {"LC_ALL=C", "TMPDIR=/tmp", NULL};
    CHECK(execve("/busybox", args, env));
}

static long millis(void) {
    struct timespec ts;
    CHECK(clock_gettime(CLOCK_MONOTONIC, &ts));
    return ts.tv_sec*1000 + ts.tv_nsec/1000000;
}

static void json_string(const unsigned char *data, size_t n) {
    putchar('"');
    for (size_t i = 0; i < n; i++) {
        unsigned char c = data[i];
        if (c < 32 || c == '"' || c == '\\') printf("\\u%04x", c);
        else putchar(c);
    }
    putchar('"');
}

static int supervise(int folder, char **args) {
    int pipes[2][2];
    struct pollfd fds[2];
    unsigned char data[2][LIMIT+1];
    size_t used[2] = {0};
    long start = millis();
    pid_t parent = getpid();
    for (int i=0; i<2; i++) {
        CHECK(pipe(pipes[i]));
        fds[i] = (struct pollfd){pipes[i][0], POLLIN, 0};
    }
    pid_t child = fork();
    CHECK(child);
    if (!child) {
        for (int i=0; i<2; i++) {
            CHECK(dup2(pipes[i][1], i+1));
            CHECK(close(pipes[i][0]));
            CHECK(close(pipes[i][1]));
        }
        sandbox(folder, args, parent);
        _exit(125);
    }
    for (int i=0; i<2; i++) close(pipes[i][1]);
    const char *status = NULL;
    while (!status && (fds[0].fd >= 0 || fds[1].fd >= 0)) {
        long left = 8000 - (millis()-start);
        if (left <= 0 || poll(fds, 2, left) <= 0) {
            status = "timeout";
            break;
        }
        for (int i=0; i<2; i++) {
            if (!fds[i].revents) continue;
            ssize_t n = read(fds[i].fd, data[i]+used[i], LIMIT+1-used[i]);
            if (n <= 0) fds[i].fd = -1;
            else used[i] += n;
            if (used[i] > LIMIT) {
                used[i] = LIMIT;
                status = "truncated";
            }
        }
    }
    // Closing both streams early must not defeat the wall clock limit.
    int code;
    while (!status) {
        pid_t done = waitpid(child, &code, WNOHANG);
        CHECK(done);
        if (done == child) break;
        if (millis()-start >= 8000) status = "timeout";
        else usleep(1000);
    }
    if (status) {
        kill(child, SIGKILL);
        CHECK(waitpid(child, &code, 0));
    }
    int rc = WIFEXITED(code) ? WEXITSTATUS(code) : -1;
    if (!status) status = rc == 125 ? "unavailable" : rc == 0 ? "completed" : "failed";
    printf("{\"status\":\"%s\",\"duration\":%ld,\"exitCode\":", status, millis()-start);
    if (rc < 0) printf("null"); else printf("%d", rc);
    printf(",\"stdout\":");
    json_string(data[0], used[0]);
    printf(",\"stderr\":");
    json_string(data[1], used[1]);
    puts("}");
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "probe"))
        return supervise(-1, (char *[]){"busybox","true",NULL});
    if (argc < 3 || argv[2][0] != '/') return 1;
    struct open_how how = {.flags=O_PATH|O_DIRECTORY, .resolve=RESOLVE_NO_SYMLINKS};
    selected_path = argv[2];
    int fd = syscall(SYS_openat2, AT_FDCWD, argv[2], &how, sizeof how);
    struct stat st, root;
    struct statfs fs;
    if (fd < 0 || fstat(fd,&st) || stat("/",&root) || fstatfs(fd,&fs) ||
        (st.st_dev == root.st_dev && st.st_ino == root.st_ino)) return 1;
    switch (fs.f_type) {
        case EXT4_SUPER_MAGIC: case XFS_SUPER_MAGIC: case BTRFS_SUPER_MAGIC:
        case TMPFS_MAGIC: case OVERLAYFS_SUPER_MAGIC: break;
        default: return 1;
    }
    char identity[64];
    snprintf(identity,sizeof identity,"%lu-%lu",st.st_dev,st.st_ino);
    if (argc == 3 && !strcmp(argv[1],"identify")) {
        printf("{\"identity\":\"%s\"}\n",identity);
        return 0;
    }
    if (argc != 4 || strcmp(identity,argv[3])) return 1;
    if (!strcmp(argv[1],"list_entries"))
        return supervise(fd,(char *[]){"busybox","ls","-1A",".",NULL});
    if (!strcmp(argv[1],"summarize_sizes"))
        return supervise(fd,(char *[]){"busybox","du","-ak","-d","1",".",NULL});
    return 1;
}
