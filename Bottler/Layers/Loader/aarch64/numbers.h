/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Linux syscall numbers on aarch64, and mmap flag values, as the stub needs
 * them. Pure preprocessor definitions so the kernel entry stub in .S can
 * include it too.
 *
 * The aarch64 table is the kernel's generic one: it keeps the "new" calls
 * only, so the calls x86 carries out of history have no numbers here. Everything
 * that lacks one - open, dup2, stat, lstat, readlink, access, fork, vfork,
 * _llseek - is left undefined, and every shared file's use of such a number is
 * guarded on it existing; the guest's C library issues the generic
 * replacement (openat, dup3, fstatat, readlinkat, faccessat, clone) instead.
 * The values below were read off the kernel's own headers, not copied: the
 * generic table's numbering differs from x86_64's almost everywhere.
 */
#ifndef LF_NUMS_LINUX_AARCH64_H
#define LF_NUMS_LINUX_AARCH64_H

#define SYS_read 63
#define SYS_write 64
#define SYS_close 57
#define SYS_lseek 62
#define SYS_openat 56
#define SYS_openat2 437
#define SYS_mmap 222
#define SYS_mprotect 226
#define SYS_munmap 215
#define SYS_prlimit64 261
#define SYS_mremap 216
#define SYS_rt_sigreturn 139
#define SYS_pread 67       /* pread64: the offset is one 64-bit argument */
#define SYS_pread64 67
#define SYS_preadv 69
#define SYS_preadv2 286
#define SYS_readv 65
#define SYS_ftruncate 46
#define SYS_dup 23
#define SYS_dup3 24
#define SYS_execve 221
#define SYS_exit 93
#define SYS_exit_group 94
#define SYS_io_uring_setup 425
#define SYS_close_range 436
#define SYS_sendfile 71
#define SYS_vmsplice 75
#define SYS_splice 76
#define SYS_copy_file_range 285
#define SYS_uname 160
#define SYS_fstat 80
#define SYS_fstatat 79     /* newfstatat */
#define SYS_newfstatat 79
#define SYS_getdents64 61
#define SYS_memfd_create 279
#define SYS_sendmsg 211
#define SYS_recvmsg 212
#define SYS_readlinkat 78
#define SYS_fcntl 25
#define SYS_faccessat 48
#define SYS_faccessat2 439
#define SYS_statx 291
#define SYS_rt_sigaction 134
#define SYS_sigaltstack 132
#define SYS_rt_sigprocmask 135
#define SYS_gettid 178
#define SYS_kill 129
#define SYS_getpid 172
#define SYS_nanosleep 101
#define SYS_madvise 233
#define SYS_geteuid 175
#define SYS_getegid 177
#define SYS_prctl 167
#define SYS_seccomp 277


/* the calls that would change a layer, extended attributes and file-system queries */
#define SYS_chdir 49
#define SYS_fchdir 50
#define SYS_getcwd 17
#define SYS_mkdirat 34
#define SYS_unlinkat 35
#define SYS_renameat 38
#define SYS_renameat2 276
#define SYS_linkat 37
#define SYS_symlinkat 36
#define SYS_fchmod 52
#define SYS_fchmodat 53
#define SYS_fchmodat2 452
#define SYS_ioctl 29
#define SYS_fchown 55
#define SYS_fchownat 54
#define SYS_truncate 45
#define SYS_utimensat 88
#define SYS_mknodat 33
#define SYS_setxattr 5
#define SYS_lsetxattr 6
#define SYS_fsetxattr 7
#define SYS_getxattr 8
#define SYS_lgetxattr 9
#define SYS_fgetxattr 10
#define SYS_listxattr 11
#define SYS_llistxattr 12
#define SYS_flistxattr 13
#define SYS_removexattr 14
#define SYS_lremovexattr 15
#define SYS_fremovexattr 16
#define SYS_statfs 43
#define SYS_fstatfs 44
#define SYS_execveat 281

#ifndef MAP_SHARED
#define MAP_SHARED 0x01
#endif
#ifndef MAP_PRIVATE
#define MAP_PRIVATE 0x02
#endif
#ifndef MAP_FIXED
#define MAP_FIXED 0x10
#endif
#ifndef MAP_ANONYMOUS
#define MAP_ANONYMOUS 0x20
#endif

#define LF_HAS_MEMFD 1

/* the stub is linked here, low enough that a guest never maps over it */
#define LF_BASE 0x10000000ULL

#endif
